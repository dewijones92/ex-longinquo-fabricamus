## What and why

<!-- What this changes and why. The title is a Conventional Commit. -->

## How it was checked

<!-- What CI showed, and what was tried in the running container. Say what was not checked. -->

## 📸 Evidence

<!-- What is true now, one line each, for CI to prove. The cheapest proof that would catch the mistake is enough. Or one line: No evidence needed: the reason.
- one-code-one-use (test "a code works once"): the name of a test in tests/*.test.mjs, or a part of it
- no-freezer-no-t3 (test "test_refuses_without_the_freezer"): the name of a test in tests/entrypoint.test.sh
-->

## Checklist

- [ ] Nothing private in files, commits, test output or this text: the repository and its build logs are public
- [ ] A new way for `container/` to fail stops T3, and has a test in `tests/entrypoint.test.sh`
- [ ] A new version pin has a Renovate manager
- [ ] The README and the decision records changed with the code
- [ ] `review-pr` reviewed the latest commit, and every finding was fixed or answered
- [ ] The owner knows that merging replaces the container and ends the chats in it
