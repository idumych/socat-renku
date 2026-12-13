# tty: open() without O_NOCTTY fails with B_NOT_ALLOWED instead of succeeding

Opening a terminal (a pty slave, and presumably a serial port) without
`O_NOCTTY` fails with `B_NOT_ALLOWED` ("Operation not allowed") when the
calling process already has a controlling terminal, or is not a session
leader. POSIX requires the open to succeed in that case and simply not make
the terminal the controlling one:

> If the process does not have a controlling terminal, and O_NOCTTY is not
> set and the file is a terminal device, it is unspecified whether the
> terminal becomes the controlling terminal of the process. [...] Otherwise
> O_NOCTTY has no effect.

The practical effect is that `cat /dev/tt/p0`, `echo x > /dev/tt/p0` and any
program that opens a tty the ordinary way fail, while the same open with
`O_NOCTTY` works. Every other system allows both.

## Reproducer

Holder — keeps a pty master open and prints the slave's name:

```c
#define _GNU_SOURCE
#include <stdio.h>
#include <stdlib.h>
#include <fcntl.h>
#include <unistd.h>
int main(void) {
	int m = posix_openpt(O_RDWR|O_NOCTTY);
	grantpt(m); unlockpt(m);
	printf("%s\n", ptsname(m));
	fflush(stdout);
	sleep(30);
	return 0;
}
```

Opener — tries the slave with a few flag combinations:

```c
#include <stdio.h>
#include <fcntl.h>
#include <errno.h>
#include <string.h>
static void t(const char *name, const char *label, int flags) {
	int f = open(name, flags);
	printf("  %-20s -> %s\n", label, f < 0 ? strerror(errno) : "ok");
	if (f >= 0) close(f);
}
int main(int argc, char **argv) {
	t(argv[1], "O_RDONLY", O_RDONLY);
	t(argv[1], "O_WRONLY", O_WRONLY);
	t(argv[1], "O_RDWR", O_RDWR);
	t(argv[1], "O_RDWR|O_NOCTTY", O_RDWR|O_NOCTTY);
	t(argv[1], "O_RDONLY|O_NOCTTY", O_RDONLY|O_NOCTTY);
	return 0;
}
```

    ./holder > /tmp/name & sleep 1
    ./opener $(cat /tmp/name)

Observed on hrev60107-2369-gedc41, x86_64:

      O_RDONLY             -> Operation not allowed
      O_WRONLY             -> Operation not allowed
      O_RDWR               -> Operation not allowed
      O_RDWR|O_NOCTTY      -> ok
      O_RDONLY|O_NOCTTY    -> ok

Expected: all five succeed.

A process that calls `setsid()` first (session leader, no controlling
terminal) can open the slave without `O_NOCTTY`, which is what points at the
controlling-terminal acquisition as the failing step rather than permissions:
the slave is `crw--w----` owned by the calling user throughout.

## How this was tested

Built both programs with the system gcc 15.3.0 on Renku hrev60107-2369-gedc41
(x86_64) and ran them as an ordinary user from Terminal. The same failure
shows up through `cat` and shell redirection, which open without `O_NOCTTY`,
and it is what makes `socat PTY,link=/tmp/foo` unusable from a second program
on Renku: the fix in that port was to add `O_NOCTTY` to every named open.
