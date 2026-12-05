# Security Policy

Thank you for taking the time to look after MillerKit. If you think you have found a
security problem, I want to hear about it, and I will take it seriously.

## How to report

Please report privately, not in a public issue, discussion, or pull request.

1. Open this repository's **Security** tab.
2. Choose **Report a vulnerability**.
3. Tell me what you found, how to reproduce it, and what you think the impact is.

That opens a private conversation between you and me on GitHub. Nobody else can
see it until we decide to publish a fix and an advisory together.

## What is in scope

MillerKit is a small shared Swift package (feedback and bug-report email, review prompts, links to other apps, and the optional ElevenLabsVoice product for bring-your-own-key speech). The sensitive parts are:

- handling of the user's ElevenLabs API key (storage, logging, or sending it anywhere other than the voice service)
- what a feedback or bug report includes, and whether anything private could end up in it unexpectedly
- URLs and deep links the package opens
- the package dependencies it pulls in, if any

If you are not sure whether something counts, report it anyway. I would rather
read one report too many than miss one.

## What to expect

- An acknowledgement within a few days.
- A straight answer on whether I can reproduce it and how serious I think it is.
- A fix or a clear plan, and a heads-up before anything is published.
- Credit in the release notes and advisory if you would like it. Just say how you
  want to be named, or that you would rather stay anonymous.

Please give me a reasonable chance to ship a fix before you share details
publicly.

## Supported versions

Security fixes go into the **latest release**. If you are on an older one, the
fix is to update.

Thank you for helping keep this project and the people who use it safe.
