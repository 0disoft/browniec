# Replace a rule in a running service

Keep the active Program handle on the Engine's owning OS thread. Compile and
inspect a candidate with the same policy and entry contract. If admission
fails, keep serving with the current Program. After validation, switch the
handle used to create new Instances. Release the service's handle to the old
Program. Any existing Instance keeps the old Program alive until the Instance
is destroyed.

Allow space for both Programs and for the Instances that may overlap. If a rule
cannot be compiled under the available quota, keep the current rule and wait
for outstanding Instances to finish before making another update. A single
owner serializes the switch with Instance creation. The current revision 2
SDK compiles synchronously on that owner, while Instance execution uses
`bc_step`. A host can cancel and drain a candidate smoke test before deciding
whether to install it.

The [SDK sample](../../examples/embed/sdk-host.c) includes a `replace` mode.
Run `sdk-host replace POLICY RUN` with the repository's pure policy and base run
configuration. Set `engine.max_programs` to 2 in a copy of the policy. The
Windows and Linux SDK builders prepare those fixtures and run the mode. It
checks that an invalid update leaves the active rule usable, that a request
already started returns 77 while new requests return 88, that live Program
quota rejects a third candidate, and that a cancelled smoke test is cleaned up.
The sample uses only the existing public revision 2 functions.
