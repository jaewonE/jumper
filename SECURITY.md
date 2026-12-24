# Reporting security problems

Report a vulnerability privately through **Security → Report a vulnerability**
on the GitHub repository, not in a public issue. Say what goes wrong, how to
make it happen, and which Jumper version you use (shown in Settings → About).

## What counts

Jumper runs scripts with your own user rights, and an action made with `make`
runs once as soon as it is created unless you turn that off in Settings → AI.
A script that does something harmful because you or an AI wrote it that way
is not a Jumper vulnerability. Jumper running something you did not ask for,
or passing your input to a shell where it could run as code, is.

Only the newest release gets fixes.
