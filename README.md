# socat for Renku OS

**[socat](http://www.dest-unreach.org/socat/) 1.8.1.3 ported to [Renku OS](https://github.com/RenkuOS/Source) and Haiku R1/beta6.**
socat establishes two bidirectional byte streams and transfers data between
them. Either end can be a file, a pipe, a device, a pseudo terminal, a UNIX
domain socket, TCP or UDP over IPv4 or IPv6, raw IP, a SOCKS or HTTP proxy
connection, an SSL connection, or the output of another program. People reach
for it as a more capable netcat, as a serial-port or network tunnel, as a
forwarder, and as a protocol-level debugging tool.

> **[Download socat 1.8.1.3-1](https://github.com/idumych/socat-renku/releases/tag/v1.8.1.3-1)**
> for Renku OS and Haiku R1/beta6. Fetch the package for your architecture, then:
>
>     pkgman install ./socat-1.8.1.3-1-x86_64.hpkg      # Renku and Haiku R1/beta6
>     pkgman install ./socat-1.8.1.3-1-arm64.hpkg       # Renku OS arm64
>
> The release also carries the upstream tarball and the patch the binaries were
> built from, and `SHA256SUMS`. See [Status](#status) for what is tested and
> what does not work.
>
> The recipe is submitted to RenkuOSPorts as
> [PR #71](https://github.com/RenkuOS/RenkuOSPorts/pull/71). If it is merged,
> socat arrives through `pkgman install socat` on Renku and these downloads
> stop being necessary.

## Where it comes from

This is a port of upstream socat, written by Gerhard Rieger and contributors
and published under the GNU GPL v2 — **not affiliated with or endorsed by**
the socat project. All the code is upstream's; this repository adds only a
patch that makes it build and behave correctly on Haiku's C library and
kernel, a package recipe, and the notes below. Upstream had never been built
for this system: there is no socat in HaikuPorts or in Renku's repositories,
and the one [forum attempt](https://discuss.haiku-os.org/t/emulation-situation/10052)
stopped at the first two compile errors.

## What the port changes

`patches/socat-1.8.1.3-haiku.patch`, 10 files, about 100 lines. Nothing is
conditional on Renku rather than Haiku; it applies to both.

| # | Change | Why |
|---|---|---|
| 1 | `#ifdef`-guard `IMAXBEL` and `VLNEXT` around the option descriptors and the option-name table, and add `IMAXBEL` to socat's existing "neutral define" list | Haiku has neither. socat already guards the neighbouring BSD-only flags the same way. |
| 2 | `#ifdef`-guard the `SOCK_RDM` case in `sockettype()` | Haiku has no `SOCK_RDM`; the `SOCK_PACKET` case beside it is already guarded. |
| 3 | Alias the `fd_set` word as `bits`, set `HAVE_FDS_BITS`, and cast the words for `%lx` | Haiku calls the member `bits`, not `fds_bits`. socat's fallback branch assumed glibc's `__fds_bits` and passed the wrong argument count to `Debug6`/`Debug8`, so it had never been compiled anywhere. |
| 4 | Map the termios flag-word index through `XIO_FLAGWORD()`, and size the union's array from `struct termios` | Haiku interleaves `c_ispeed`/`c_ospeed` between the four flag words, so words 0..3 sit at offsets 0, 2, 4, 6. Without this every termios option wrote the wrong word; socat's own start-up assertion caught it. |
| 5 | Derive the `F_GET*` command through `XIO_FCNTL_GET()` instead of `F_SET*-1` | Haiku numbers the `fcntl` commands as bit flags (`F_GETFD` 0x2, `F_SETFD` 0x4), not consecutively. Another start-up assertion. |
| 6 | Treat `EBADF` as end of file on a pty read, next to `EIO` | Haiku's tty driver reports `EBADF` where POSIX gives `EIO` once the slave closes ([renku-bugs/2](renku-bugs/2-pty-master-read-ebadf.md)). |
| 7 | Add `O_NOCTTY` to every named `open()` | Haiku refuses to open a terminal without it unless the caller is a session leader with no controlling terminal ([renku-bugs/1](renku-bugs/1-tty-open-without-noctty.md)). Without this, `socat - /dev/ports/…` and anything using a `PTY,link=` fail outright. |
| 8 | Reject `getaddrinfo` with neither node nor service, and initialise `res` | **An upstream crash**, not a Haiku issue: socat left `*res` unassigned on that path and then walked it. `bind=` with an empty value segfaults. Written up for upstream in [upstream-socat/](upstream-socat/xiogetaddrinfo-uninitialised-res.md). |
| 9 | `test.sh`: Haiku branches for `ifconfig`, `netstat` and the `env` path, and skip the fd-leak test when the limit cannot be lowered | Test-suite only. Without them the suite reported "tcp4 not available on host" and skipped about a third of its tests. |

Sockets live in `libnetwork` on Haiku, which socat's `configure` does not look
for. Configuring without `LIBS=-lnetwork` silently fails every socket feature
probe — `HAVE_GETADDRINFO`, `HAVE_INET_NTOP`, `HAVE_SOCKET` and the rest come
out undefined and the link fails at the end. The recipe passes it.

## Status

Built and tested on Renku OS hrev60107-2369-gedc41, x86_64, with gcc 15.3.0
and OpenSSL 3.5.7. The arm64 package was built and tested separately; see
[arm64](#arm64) below.

| Part | State |
|---|---|
| Build, x86_64 and arm64 | Clean, no warnings of substance |
| socat's own test suite (608 tests), x86_64 | **357 pass, 54 fail, about 195 skipped.** The skips are features not built on this system, tests marked Linux-only by upstream, and tests needing root. |
| TCP, UDP, IPv4 and IPv6 | Work; exercised by the suite and by hand |
| UNIX stream, datagram and seqpacket sockets | Work |
| `EXEC`, `SYSTEM`, pipes, socketpairs | Work |
| Pseudo terminals (`PTY`, `EXEC:…,pty`) | Work, with change 7 above |
| OpenSSL, including DTLS and the SOCKS and proxy clients | Work |
| `READLINE` | Works, verified by hand through a pty; its suite test cannot pass (see below) |
| `filan`, `procan` | Work |
| Renku OS arm64 | Builds, installs, relays traffic — tested on emulated arm64 (see below) |

### arm64

`socat-1.8.1.3-1-arm64.hpkg` was built **natively inside an emulated arm64
QEMU machine**, not cross-built: this work was done on a Haiku host, which has
no cross toolchain for aarch64-haiku and none of the Linux tools the usual
cross-build needs. The guest is Renku OS arm64 nightly build00119
(hrev60072+2732), installed from the nightly image onto a 20 GB disk (16.4 GiB
free afterwards), with OpenSSL 3 and readline from Renku's arm64 ports
repository.

The binaries are AArch64 ELF64 and link only `libbsd`, `libnetwork`,
`libreadline.so.8`, `libssl.so.3`, `libcrypto.so.3` and `libroot`. On that
machine socat relayed TCP through an `EXEC`'d program, ran an `EXEC` address,
and carried data over a UNIX socket; the `.hpkg` was then installed with
`pkgman` and the installed binary relayed TCP again. The same patch builds it,
with no arm64-specific changes.

**The full test suite was not run on arm64** — an hour of tests on x86_64 is
far longer than that under emulation. Treat arm64 as "builds, installs and
carries traffic, tested on emulated arm64", not as "suite-verified".

**Known limits.** `TUN`/`TAP`, the `INTERFACE` address, SCTP, DCCP, UDP-Lite,
VSOCK, POSIX message queues, abstract UNIX sockets, network namespaces and
tcpwrappers are not built: the system has none of them. Features Haiku lacks
that are visible in behaviour: no `IPV6_V6ONLY=0`, so one socket cannot serve
both IPv4 and IPv6; the `so-reuseport` option and UDP listen-and-fork
rebinding do not work; `ip-add-membership` needs a second local IPv4 address,
which Renku's loopback does not provide.

**Why the 54 failures.** They group into four kinds, none of which is socat
being broken on this system:

- **The suite assumes Linux's numbers** (the 7 `SOCKET_*` tests, `IOCTL_VOID`).
  They pass `AF_INET` as 2 and hand-build a Linux `sockaddr`; Haiku's
  `AF_INET` is 1 and its `sockaddr` carries a BSD `sa_len`. Running
  `SOCKET-CONNECT:1:6:…` by hand works, so the address type itself is fine.
- **The suite cannot find a second local address or an interface name on
  Haiku** (the four multicast tests, and the broadcast ones it skipped).
  Haiku's loopback is only 127.0.0.1, so the Linux trick of binding
  127.1.0.1 does not work.
- **Renku's network stack or kernel differs** — `IPV6ONLY0`, `SO_REUSEPORT`,
  `USE_IPV6_JOIN_GROUP`, the `IPV6_HOPLIMIT` ancillary-data tests, the UDP
  listen-fork tests, `UDP_CONNECT_EOF`, the `unix-bind-tempname` tests,
  `RES_NSADDR`. Not investigated one by one.
- **Renku's OpenSSL build** excludes the `aNULL` ciphers `OPENSSL_ANULL` wants.

`READLINE`'s own test is the only failure traceable to a Renku bug that the
port does not work around: its wrapper drives socat through FIFOs opened
non-blocking, and `read()` on a non-blocking FIFO with no writer returns
`EAGAIN` on Renku where POSIX requires 0
([renku-bugs/3](renku-bugs/3-fifo-nonblocking-read-eagain.md)).

## Renku and upstream bugs found while porting

Three Renku/Haiku kernel deviations, each with a short reproducer in plain
POSIX C, written up in [renku-bugs/](renku-bugs/) for RenkuOS/Source. Nothing
has been filed yet. One upstream socat crash is in
[upstream-socat/](upstream-socat/).

## Using it

Nothing is Haiku-specific in the command line; the man page is `man socat`.

    socat -                       TCP:example.org:80        # a raw TCP client
    socat TCP-LISTEN:8080,reuseaddr,fork  TCP:10.0.0.5:80   # a forwarder
    socat -                       /dev/ports/usb0,b115200,raw,echo=0   # see /dev/ports/
    socat PTY,link=/tmp/ttyV0,raw  TCP:host:4000            # a virtual serial port
    socat FILE:/dev/null           UNIX-LISTEN:/tmp/sock,fork

`filan` reports what a file descriptor is; `procan` reports what the system
looks like to socat. `socat -V` lists the features this build has.

## Building

On Renku or Haiku, with `haiku_devel`, `openssl3_devel` and `readline_devel`
installed:

    wget http://www.dest-unreach.org/socat/download/socat-1.8.1.3.tar.gz
    tar xzf socat-1.8.1.3.tar.gz
    cd socat-1.8.1.3
    patch -p1 < ../patches/socat-1.8.1.3-haiku.patch
    LIBS="-lnetwork" ./configure --prefix=/boot/system --enable-readline
    make
    ./test.sh                     # the full suite, about an hour

`net-misc/socat/` is a haikuporter recipe with the same patch, submitted to
RenkuOSPorts as [PR #71](https://github.com/RenkuOS/RenkuOSPorts/pull/71).
With a ports tree configured, `haikuporter socat` builds it.

`tools/build-arm64.sh` is the script that does the whole arm64 build inside
the VM: it fetches the tarball and the patch over the guest's network, builds,
smoke-tests, packages, installs the result and sends the `.hpkg` back.
`tools/mbr.py` writes the nightly's partition layout into a disk image, which
is what let the arm64 VM be set up on a Haiku host at all — `sfdisk` has no
Haiku port.

## Licence

socat is GNU GPL v2, with the OpenSSL exception in `COPYING.OpenSSL`. The
patch and the packaging here are offered under the same terms.
