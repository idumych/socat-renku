# fifo: non-blocking read with no writer returns EAGAIN instead of 0

A FIFO opened `O_RDONLY|O_NONBLOCK` with no writer returns `EAGAIN` from
`read()`. POSIX requires 0, that is end of file, and says so without
exempting the non-blocking case:

> When attempting to read from an empty pipe or FIFO: If no process has the
> pipe open for writing, read() shall return 0 to indicate end-of-file.

`EAGAIN` is only specified for the case where the pipe *is* open for writing
but has no data. `poll()` already reports the state correctly (`POLLHUP`),
so the two disagree: a program told by `poll()` that the descriptor is ready
then gets `EAGAIN` from the read it was invited to make.

## Reproducer

```c
#include <stdio.h>
#include <fcntl.h>
#include <unistd.h>
#include <errno.h>
#include <string.h>
#include <sys/stat.h>
#include <poll.h>
int main(void) {
	unlink("/tmp/ft.fifo");
	mkfifo("/tmp/ft.fifo", 0666);
	int f = open("/tmp/ft.fifo", O_RDONLY|O_NONBLOCK);
	struct pollfd p = { .fd = f, .events = POLLIN };
	int n = poll(&p, 1, 0);
	printf("poll():  n=%d revents=0x%x (POLLHUP=0x%x)\n", n, p.revents, POLLHUP);
	char buf[64];
	errno = 0;
	ssize_t r = read(f, buf, sizeof buf);
	printf("read():  %zd errno=%s\n", r, r < 0 ? strerror(errno) : "-");
	printf("expected: 0 (end of file)\n");
	return 0;
}
```

Observed on hrev60107-2369-gedc41, x86_64:

    poll():  n=1 revents=0x80 (POLLHUP=0x80)
    read():  -1 errno=Operation would block
    expected: 0 (end of file)

## How this was tested

Built with the system gcc 15.3.0 on Renku hrev60107-2369-gedc41 (x86_64) and
run as an ordinary user, with no writer ever opening the FIFO. Found while
porting socat 1.8.1.3: its `READLINE` test drives socat through a pair of
FIFOs opened with the `nonblock` option, and socat aborts with
"Operation would block" where on other systems it sees a clean end of file.
This is the one test of socat's 608 that the Renku port cannot pass, and it
is not worked around in the port.
