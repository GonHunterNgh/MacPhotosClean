cask "macphotosclean" do
  version "1.0.0"
  sha256 :no_check # Replace with SHA256 of MacPhotosClean.dmg upon publishing a GitHub Release

  url "https://github.com/GonHunterNgh/MacPhotosClean/releases/download/v#{version}/MacPhotosClean.dmg"
  name "MacPhotosClean"
  desc "100% offline native macOS Apple Photos cleaner, 512-D CoreML People Linker, HEIC/HEVC compressor & 1080p video studio"
  homepage "https://github.com/GonHunterNgh/MacPhotosClean"

  depends_on macos: ">= :sequoia"

  app "MacPhotosClean.app"

  zap trash: [
    "~/Library/Application Support/MacPhotosClean",
    "~/Library/Preferences/com.gonhunter.macphotosclean.plist",
  ]
end
