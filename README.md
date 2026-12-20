# Stream History (Unofficial)

An iPhone app for reading your Spotify **extended streaming history**. Not made by or connected to Spotify.

- **Overview:** listening time, plays, songs, artists, top song, top artist and busiest day
- **Top:** top songs, artists and albums, ranked by minutes or plays
- **History:** every play by day with album art, song title and artist, plus search
- **Month and year picker** on every screen (‹ March 2024 ›), or all time
- Tap a song to open it in Spotify

Your history is read and kept on the phone. Album covers come from Spotify's public link previews (no login) and are saved after the first load.

## Get your history

1. On spotify.com, open **Account → Privacy settings**.
2. Request **Extended streaming history**. Spotify emails a download link, which can take a few weeks.
3. In the app, tap **Import** and pick `my_spotify_data.zip`, or the `Streaming_History_Audio_*.json` files inside it.

The basic "Account data" export (`StreamingHistory_music_*.json`) also works, but it has no album names or covers.

## Download

Latest unsigned IPA (sign it with Signulous, Sideloadly or AltStore):

```
https://github.com/hotwheelz3000/spotify-history-app/releases/download/latest/StreamHistory-1.0.ipa
```

Later builds add a build number to the file name (`StreamHistory-1.0-2.ipa`). The release page always has the current link.

Built with [xtool](https://xtool.sh) on GitHub Actions from `hotwheelz3000/my-ios-app-template`.
