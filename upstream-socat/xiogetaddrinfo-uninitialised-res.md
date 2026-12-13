# socat 1.8.1.3: `bind=` with an empty value reads an uninitialised pointer

`_xiogetaddrinfo()` (xio-ip.c) assigns `*res` only inside

    if (node != NULL || service != NULL) {
       ...
       error_num = Getaddrinfo(node, service, &hints, res);
       ...
    }

When both `node` and `service` are NULL the block is skipped, `*res` is never
written, and the function returns 0, so the caller treats it as success.

Its caller `xiogetaddrinfo()` declares

    struct addrinfo *res;

without an initialiser and passes `&res`, then immediately walks the list to
count records:

    aip = res;
    while (aip != NULL) { ++ain; aip = aip->ai_next; }

so on the both-NULL path it walks whatever was on the stack.

`retropt_bind()` (xioopts.c) reaches this with

    xioresolve(hostname[0] != '\0' ? hostname : NULL, portp, ...)

whenever `bind=` is given an empty value, which is easy to produce from a
script whose address variable is unset.

## Reproducing

    $ socat -u - "UDP4-SENDTO:224.255.255.254:9999,bind="

On Linux/glibc the stack happens to hold NULL often enough that this usually
looks fine. On Haiku it is a reliable crash:

    socat[93574] D _xiogetaddrinfo(node="NULL", service="NULL", family=1, socktype=2, protocol=17, ai_flags={0x0001/0x0000} }, res=0x7ff0d2eaeea8
    socat[93574] D calloc(4, 8)
    socat[93574] D calloc() -> 0xd84e094da0
    socat[93574] N socat_signal(): handling signal 11
    socat[93574] E exiting on signal 11
    socat[93574] N exit(139)

The `calloc(4, 8)` is `Calloc(ain+2, ...)` with `ain` counted from the
uninitialised pointer: two records that do not exist.

Note this is reached before any call to the system `getaddrinfo()`, so it is
not a libc difference; the platform only decides whether the garbage pointer
happens to be NULL.

## Suggested fix

Reject the case where there is nothing to resolve, next to the existing
empty-service check, which has the same shape:

```diff
--- a/xio-ip.c
+++ b/xio-ip.c
@@
+   if (node == NULL && service == NULL) {
+      Error("_xiogetaddrinfo(): neither node nor service");
+      return EAI_NONAME;
+   }
    if (service && service[0]=='\0') {
       Error("_xiogetaddrinfo(): empty port and service");
       return EAI_NONAME;
    }
```

`getaddrinfo()` itself is required to fail when both are NULL, so this only
makes socat agree with it. Initialising `struct addrinfo *res = NULL;` in
`xiogetaddrinfo()` is worth doing as well, so that any other path that
misses the assignment degrades to "no records" instead of undefined
behaviour.

With both applied, the command above reports

    socat[95779] E _xiogetaddrinfo(): neither node nor service

and a normal `bind=127.0.0.1` is unaffected.

## How this was tested

socat 1.8.1.3 built from the release tarball with gcc 15.3.0 on Renku OS
hrev60107-2369-gedc41 (x86_64, a Haiku R1/beta6 fork), found while porting it
to that system. The crash was traced with `socat -d -d -d -d`; the fix was
verified against the reproducer and against the test suite, where it changes
tests 214, 215, 217 and 218 from a crash to a clean error. (Those four still
do not pass there, because the suite cannot find a second local IPv4 address
on Haiku and so passes an empty `bind=` in the first place.)
