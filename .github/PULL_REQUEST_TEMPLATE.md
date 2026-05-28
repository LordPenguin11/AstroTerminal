## Summary

<!-- One paragraph: what changes, why. -->

## Test plan

- [ ] `swift test --package-path Packages/AstroCore` passes
- [ ] `swift test --package-path Packages/AstroKit` passes
- [ ] `swift test --package-path Packages/AstroTerminalUI` passes
- [ ] `xcodebuild -project Apps/AstroTerminal/AstroTerminal.xcodeproj -scheme AstroTerminal -configuration Debug build` succeeds
- [ ] Manual smoke (describe what you ran)

## Boundary checks

- [ ] `AstroCore` does not import `SwiftUI`, `AppKit`, or `SwiftTerm`
- [ ] `AstroKit` does not import `SwiftUI` or `AppKit`
- [ ] The app target does not import `AstroCore` (goes through `AppEnvironment`)

## Related

Issue: #...

## Notes for reviewers

<!-- Anything non-obvious: tradeoffs, follow-ups, rationale for unusual choices. -->
