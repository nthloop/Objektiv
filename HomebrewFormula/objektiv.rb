# frozen_string_literal: true

class Objektiv < Formula
  desc "Menu bar utility for switching the default browser"
  homepage "https://github.com/nthloop/Objektiv"
  license "MIT"
  head "https://github.com/nthloop/Objektiv.git", branch: "master"

  depends_on xcode: :build
  depends_on macos: :monterey

  deny_network_access!

  def install
    # Both architectures, because one bottle serves every Mac.
    xcodebuild "-project", "Objektiv.xcodeproj",
               "-target", "Objektiv",
               "-configuration", "Release",
               "ARCHS=arm64 x86_64",
               "SYMROOT=build",
               "CODE_SIGN_IDENTITY=-"

    # Anywhere outside a folder called Applications, the app offers to move itself.
    (prefix/"Applications").install "build/Release/Objektiv.app"
  end

  def caveats
    <<~EOS
      To start Objektiv:
        open #{opt_prefix}/Applications/Objektiv.app

      To list it in your Applications folder:
        ln -s #{opt_prefix}/Applications/Objektiv.app /Applications/

      Objektiv restarts after an upgrade, waiting for any open menu, overlay
      or preferences to close. If it was off and you use "Launch on Login",
      open it once to update the login item before you log out.
    EOS
  end

  test do
    app = prefix/"Applications/Objektiv.app"
    assert_path_exists app/"Contents/Resources/ThirdPartyNotices.txt"
    system "/usr/bin/codesign", "--verify", "--strict", app
    archs = shell_output("/usr/bin/lipo -archs #{app}/Contents/MacOS/Objektiv").split
    assert_equal %w[arm64 x86_64], archs.sort
  end
end
