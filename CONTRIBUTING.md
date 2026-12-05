# Contributing to MillerKit

Thanks for being here. MillerKit is a small, dependency-free Swift package of shared helpers: a feedback and bug-report path, a review prompt, links to other apps, and an optional bring-your-own-key voice product (ElevenLabsVoice).

Small fixes, bug reports, and good questions are all welcome. You do not need to
ask permission to fix a typo or a clear bug.

## Before you start

- For anything bigger than a small fix (a new feature, a behavior change, a big
  refactor), please **open an issue first** so we can agree on the shape before
  you spend your time.
- Look through existing issues and pull requests in case someone is already on it.
- Be kind. This project follows the [Code of Conduct](CODE_OF_CONDUCT.md).
- Found a security problem? Please do not open a public issue. Follow
  [SECURITY.md](SECURITY.md) instead.

## Building and testing

```bash
swift build
swift test
```

The package supports iOS 16, macOS 13, tvOS 16 and watchOS 9, so please do not use newer APIs without an `@available` guard. There are two library products, `MillerKit` and `ElevenLabsVoice`, each with its own test target.

## Code style

Keep it small and dependency-free; that is the whole point. Follow the surrounding code. User-facing strings go in the string catalog under `Sources/MillerKit/Resources` and are read from `Bundle.module`.

## Sending a pull request

1. Fork the repository and make a branch from `main`.
2. Keep the change focused. One idea per pull request is much easier to review.
3. Run the checks above and say in the description what you ran.
4. Describe what changed and why, and link the issue if there is one.

I read every pull request. I may ask for changes, and I may sometimes say no to
something that is good but does not fit; I will always tell you why.

## License of your contributions

MillerKit is released under the terms in [LICENSE](LICENSE). By opening a pull request you
agree that your contribution is licensed under those same terms. There is no CLA
and no sign-off requirement.

## Reporting bugs

Open an issue and include:

- what you expected, and what happened instead
- the smallest steps that reproduce it
- version or commit, and your OS
- which product (MillerKit or ElevenLabsVoice) and which platform

Thank you for helping make MillerKit better.
