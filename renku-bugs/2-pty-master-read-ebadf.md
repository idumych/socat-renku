# tty: reading a pty master after the slave closes gives EBADF, not EIO

When the last file descriptor on a pty slave is closed, a `read()` on the
master fails with `B_FILE_ERROR` (`EBADF`, "Bad file descriptor"). Linux, the
BSDs and Solaris all return `EIO` there, and `EIO` on a master read is the
conventional way for a program to notice that the child on the other end has
gone. `EBADF` is also actively misleading: the descriptor is perfectly valid.

## Reproducer

```c
#define _GNU_SOURCE
#include <stdio.h>
#include <stdlib.h>
#include <fcntl.h>
#include <unistd.h>
#include <errno.h>
#include <string.h>
int main(void) {
	char buf[64];
	int m = posix_openpt(O_RDWR|O_NOCTTY);
	grantpt(m); unlockpt(m);
	int s = open(ptsname(m), O_RDWR|O_NOCTTY);
	write(s, "x\n", 2);
	printf("read with slave open:      %zd\n", read(m, buf, sizeof buf));
	close(s);
	errno = 0;
	ssize_t n = read(m, buf, sizeof buf);
	printf("read after slave closed:   %zd errno=%d (%s)\n",
	       n, errno, strerror(errno));
	printf("expected:                  -1 errno=%d (%s)\n",
	       EIO, strerror(EIO));
	return 0;
}
```

Observed on hrev60107-2369-gedc41, x86_64:

    read with slave open:      3
    read after slave closed:   -1 errno=-2147459072 (Bad file descriptor)
    expected:                  -1 errno=-2147483647 (I/O error)

## How this was tested

Built with the system gcc 15.3.0 on Renku hrev60107-2369-gedc41 (x86_64) and
run as an ordinary user. Found while porting socat 1.8.1.3, whose pty read
path treats `EIO` as "the slave closed" and turns it into a normal end of
file; on Renku it instead aborted the transfer with a fatal error, so the
port had to treat `EBADF` as end of file too.
