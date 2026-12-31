# Contributing

Thank you! Bug reports, tests on real iPhones, corrections to the French, and code are all welcome.

## Reports

Use the issue forms. **Never attach your Mullvad files or keys.** The live log (Settings › Live log) is cleaned, but read it before you share it.

## Code

- Decisions belong in `Core/`, without any Apple UI, with a test. `swift test --package-path Core` runs on Linux too.
- The loopback is in `Tunnel/loopback/`: `cd Tunnel && go test -race ./...`.
- `Vendor/WireGuardKit` is WireGuard's code. Change as little as possible there, and write it into its `CHANGES.md`.
- Everything that moves uses `Motion`, every colour comes from the palette, and every word is in `Localizable.strings` in both languages. `python3 tools/words.py` checks the last one.
- New screens need a picture in `tools/pictures.sh`, and have to work with VoiceOver, large text, strong contrast and Reduce Motion.
- Keep dependencies few. Tests use made-up keys, never real ones.

You don't need a Mac: every pull request is built and photographed by GitHub. Look at the pictures of your change in the run's artifacts.

## Licence of what you contribute

Your contribution is released under GPL-3.0 like the rest. By opening a pull request you also say that it is your own work, and you allow the owner of this repository (TrapNewz) to release it under other terms as well. The App Store's terms don't go together with the GPL, so without this Loopway could never be offered there. The public version stays under GPL-3.0.

If you bring in code by someone else, say so, and only if its licence allows it.
