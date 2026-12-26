# Lotify

A local music app. The Mac app downloads songs from YouTube links, and the iPhone app syncs them over Wi-Fi.

## Run it

1. Install the tools: `brew install yt-dlp ffmpeg deno`
2. Open `Lotify.xcodeproj` in Xcode.
3. Mac app: turn **App Sandbox** off in Signing & Capabilities, then run the `Lotify` scheme.
4. Paste a link to download a song, then turn on **Share to iPhone**.
5. iPhone app: run the `ios` scheme on the same Wi-Fi, open the **Sync** tab and tap **Connect to Mac**.

Requires macOS and Xcode 26 or later.
