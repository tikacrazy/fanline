# Distribution Notes (Prepared for F8 Review)

## 1. Snippet for `tikacrazy/README.md`
```markdown
- **[Fanline](https://github.com/tikacrazy/fanline)** — Temperatures and fan control in your Mac menu bar (replaces Macs Fan Control).
```

## 2. Homebrew Cask (`Casks/fanline.rb`)
```ruby
cask "fanline" do
  version "1.0.0"
  sha256 "REPLACE_WITH_DIST_SHA256"

  url "https://github.com/tikacrazy/fanline/releases/download/v#{version}/Fanline-#{version}.zip"
  name "Fanline"
  desc "Temperatures and fan control in your Mac menu bar"
  homepage "https://github.com/tikacrazy/fanline"

  depends_on macos: ">= :sonoma"

  app "Fanline.app"

  uninstall launchctl: "io.github.tikacrazy.fanline.helper",
            delete:    [
              "/Library/PrivilegedHelperTools/io.github.tikacrazy.fanline.helper",
              "/Library/LaunchDaemons/io.github.tikacrazy.fanline.helper.plist",
            ]

  zap trash: [
    "~/Library/Preferences/io.github.tikacrazy.fanline.plist",
  ]
end
```
