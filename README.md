# Stream History (Unofficial)

An iPhone app for reading your Spotify **extended streaming history**. Not made by or connected to Spotify.

- **Overview:** listening time, plays, songs, artists, top song, top artist and busiest day
- **Top:** top songs, artists and albums, ranked by minutes or plays, with search
- **History:** every song play by day (short plays and music videos too, no podcasts or audiobooks) with album art, song title and artist, plus search
- **Day, month and year picker** on every screen (‹ March 2024 ›), or all time
- **Song, artist and album pages:** plays, listening time, first and last play, longest and current streak, plays by year, when you play it (by hour and weekday), every date played (filter by year, tap a date to see everything you played that day), and buttons to open it in Spotify or YouTube Music (songs open straight to the match, which is looked up online the first time)
- **Favorites:** tap the heart on a song, artist or album (or touch and hold it in Top or History) to keep it in the Favorites tab
- **On This Day:** what you played on today's date in past years
- **New finds:** songs and artists you first played in the month or year showing
- **Forgotten favorites:** songs you played 10+ times and haven't played in 6 months or more
- **Last.fm sync:** adds plays scrobbled after your Spotify export ends, each time you open the app
- **Year recap:** a year's top songs, artists and hours as an image to save or share
- **Import summary:** the dates and plays found in each file, and anything that couldn't be read

Your history is read and kept on the phone. Album covers come from Spotify's public link previews (no login) and are saved after the first load.

## Get your history

1. On spotify.com, open **Account → Privacy settings**.
2. Request **Extended streaming history**. Spotify emails a download link, which can take a few weeks.
3. In the Files app, put `my_spotify_data.zip` in **On My iPhone → Stream History → Import** (the folder appears after you open the app once). An unzipped folder works too.
4. Open the app. It reads anything new in the folder by itself, and leaves your files where they are. **Import from folder** reads the folder again, and **Pick a file instead** opens the file picker.

Importing adds to what's already there, and plays you already have aren't added twice. If the zip was cut off, the app reads what it can and says so. To leave out skipped songs, turn on **Hide plays under 30 seconds** in Settings.

## Themes

Settings → **Theme** has 20 themes: Lime, Ultraviolet, Ink, Mono, Ember, Ocean, Rose, Olive and Paper, plus Bloom, Midnight, Sunset, Forest, Neon, Vapor, Ice, Grape, Gold, Pastel and Lo-fi from ChopBloom. **Use my own colors** starts from the theme you picked and lets you change the background, cards and both accents. Text and grey labels pick light or dark by themselves, and the build checks every theme for 4.5:1 contrast.

The look follows a music-app style: compact Helvetica Neue, pill buttons with uppercase labels, a round play button, 6–8 point corners, no border lines, heavy shadows and tight track lists. The accent colour only marks things you tap or that are switched on.

## Keep it current with Last.fm

If your Spotify scrobbles to Last.fm, open **Settings → Last.fm**, enter your username and your API key (find or make one at last.fm/api/accounts), and tap **Sync now**. After that it syncs whenever you open the app (at most every 15 minutes).

- Plays already in your Spotify export aren't added twice: the same song starting within two minutes counts as the same play. A newer export takes over where they overlap.
- Plays scrobbled from other apps come in too.
- **Now playing:** while the app is open it checks Last.fm every 30 seconds and shows the song you're playing at the top of Overview and History. When the song changes, it syncs straight away.
- Lengths and covers for songs that aren't in your Spotify files are looked up on Last.fm (up to 400 songs per sync). When Last.fm has no length, the time is left blank and counts as no listening time. Last.fm doesn't log skips.
- The key stays on your phone. It isn't in this repo.

The basic "Account data" export (`StreamingHistory_music_*.json`) also works, but it has no album names or covers.

## Download

Latest unsigned IPA (sign it with Signulous, Sideloadly or AltStore):

```
https://github.com/hotwheelz3000/spotify-history-app/releases/latest
```

Each new build of a version has a higher number at the end of the file name. The release page always has the current link.

Built with [xtool](https://xtool.sh) on GitHub Actions from `hotwheelz3000/my-ios-app-template`.
