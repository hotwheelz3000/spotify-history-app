# Stream History (Unofficial)

An iPhone app for reading your Spotify **extended streaming history**. Not made by or connected to Spotify.

- **Overview:** listening time, plays, songs, artists, top song, top artist and busiest day
- **Top:** top songs, artists and albums, ranked by minutes or plays
- **History:** every song play by day (short plays and music videos too, no podcasts or audiobooks) with album art, song title and artist, plus search
- **Month and year picker** on every screen (‹ March 2024 ›), or all time
- Tap a song to open it in Spotify
- **Import summary:** the dates and plays found in each file, and anything that couldn't be read

Your history is read and kept on the phone. Album covers come from Spotify's public link previews (no login) and are saved after the first load.

## Get your history

1. On spotify.com, open **Account → Privacy settings**.
2. Request **Extended streaming history**. Spotify emails a download link, which can take a few weeks.
3. In the Files app, put `my_spotify_data.zip` in **On My iPhone → Stream History → Import** (the folder appears after you open the app once). An unzipped folder works too.
4. Open the app. It reads anything new in the folder by itself, and leaves your files where they are. **Import from folder** reads the folder again, and **Pick a file instead** opens the file picker.

Importing adds to what's already there, and plays you already have aren't added twice. If the zip was cut off, the app reads what it can and says so. To leave out skipped songs, turn on **Hide plays under 30 seconds** in Settings.

The basic "Account data" export (`StreamingHistory_music_*.json`) also works, but it has no album names or covers.

## Download

Latest unsigned IPA (sign it with Signulous, Sideloadly or AltStore):

```
https://github.com/hotwheelz3000/spotify-history-app/releases/download/latest/StreamHistory-1.0-4.ipa
```

Each new build of a version has a higher number at the end of the file name. The release page always has the current link.

Built with [xtool](https://xtool.sh) on GitHub Actions from `hotwheelz3000/my-ios-app-template`.
