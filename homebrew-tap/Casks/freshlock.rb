cask "freshlock" do
  version "2.0"
  sha256 "c1a46248bc2f288478706a0cc09f0074d93b1192abc213ba11fa55ca25adb79e"

  url "https://github.com/tame-gg/freshlock/releases/download/v#{version}/FreshLock.zip"
  name "FreshLock"
  desc "Protect any macOS app with Touch ID, Apple Watch, or your Mac password"
  homepage "https://github.com/tame-gg/freshlock"

  depends_on macos: :sequoia

  app "FreshLock.app"

  # Clear Gatekeeper quarantine so macOS does not report the non-notarized app as
  # "damaged" and refuse to open it.
  #
  # Preserve the signature from the release archive when it verifies.
  postflight do
    app_path = "#{appdir}/FreshLock.app"
    system_command "/usr/bin/xattr", args: ["-cr", app_path]
    verified = system_command("/usr/bin/codesign",
                              args: ["--verify", "--strict", app_path],
                              must_succeed: false)
    unless verified.success?
      system_command "/usr/bin/codesign",
                     args: ["--force", "--deep", "--sign", "-", app_path],
                     sudo: false
    end
  end

  # FreshLock stores its configuration under Application Support and registers a
  # login item; clean both up on uninstall.
  uninstall login_item: "FreshLock",
            quit:       "gg.tame.freshlock"

  zap trash: [
    "~/Library/Application Support/FreshLock",
    "~/Library/Preferences/gg.tame.freshlock.plist",
  ]

  caveats <<~EOS
    FreshLock needs Accessibility permission to place its lock overlay above other
    apps. Grant it in System Settings → Privacy & Security → Accessibility.

    FreshLock 2.0 is ad-hoc signed and is not Apple-notarized. After updating,
    check Accessibility and grant access again if macOS asks.

    FreshLock is a userland deterrent, not an OS-enforced security boundary. See
    the project's SECURITY.md for the honest threat model.
  EOS
end
