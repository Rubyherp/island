# Security

## Supported versions

The latest release, and only the latest. A fix ships as a new tag; older builds are not patched.

## Reporting a problem

Use **Security → Report a vulnerability** on this repository. That opens a private advisory — please
do not file something exploitable as a public issue.

This is one person's project, so expect an acknowledgement within a week and a fix after that rather
than within hours.

## What Island can reach

Island is not sandboxed and asks for permissions one at a time: Calendar and Reminders (read, plus
completing a reminder), Apple Events to Music and Spotify, screen capture for the mirror, the
microphone for the level meter, and an audio tap for the visualizer. It has no account. Its only
network request is a version check against this repository's releases.

## What is not protected

Release zips are ad-hoc signed and **not notarized**, so macOS cannot tell a tampered download from a
real one and no Apple Developer identity vouches for them. Each release publishes a `SHA256SUMS` file
next to the zip; check the download against it before running it.
