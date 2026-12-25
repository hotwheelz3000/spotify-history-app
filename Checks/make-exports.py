"""Writes made-up Spotify exports for ImportCheck. Usage: make-exports.py OUT_DIR"""
import datetime, io, json, os, sys, zipfile

out = sys.argv[1]
os.makedirs(out + "/loose", exist_ok=True)
start = datetime.datetime(2015, 1, 1)


def play(n, ms, **kw):
    ts = (start + datetime.timedelta(minutes=7 * n)).strftime("%Y-%m-%dT%H:%M:%SZ")
    row = dict(ts=ts, platform="ios", ms_played=ms, conn_country="US", ip_addr="0.0.0.0",
               master_metadata_track_name=None, master_metadata_album_artist_name=None,
               master_metadata_album_album_name=None, spotify_track_uri=None, episode_name=None,
               episode_show_name=None, spotify_episode_uri=None, audiobook_title=None, audiobook_uri=None,
               audiobook_chapter_uri=None, audiobook_chapter_title=None, reason_start="fwdbtn",
               reason_end="fwdbtn", shuffle=False, skipped=True, offline=None, offline_timestamp=None,
               incognito_mode=False)
    row.update(kw)
    return row


def song(n, ms):
    k = n % 9000
    return play(n, ms, master_metadata_track_name=f"Song {k} é", master_metadata_album_artist_name=f"Artist {k % 700}",
                master_metadata_album_album_name=f"Album {k % 2000}", spotify_track_uri=f"spotify:track:id{k}")


rows = [song(n, [0, 1500, 12000, 180000][n % 4]) for n in range(60000)]
rows[500:500] = [dict(rows[499]), dict(rows[499])]  # the real export has identical rows too
extra = [play(70001, 9000, episode_name="Ep", episode_show_name="Show", spotify_episode_uri="spotify:episode:e"),
         play(70002, 9000, audiobook_title="Book", audiobook_uri="spotify:show:b", audiobook_chapter_title="One",
              audiobook_chapter_uri="spotify:episode:c"),
         play(70003, 900)]
files = {"Streaming_History_Audio_2015.json": rows[:25000], "Streaming_History_Audio_2016.json": rows[25000:50000],
         "Streaming_History_Audio_2017.json": rows[50000:] + extra, "Streaming_History_Video_2017.json": [song(70010, 4000)]}


class Stream(io.RawIOBase):  # can't seek, so sizes come after each file, like Spotify's zip
    def __init__(self, f): self.f = f
    def writable(self): return True
    def write(self, b): return self.f.write(b)


with open(out + "/full.zip", "wb") as f, zipfile.ZipFile(Stream(f), "w", zipfile.ZIP_DEFLATED) as z:
    for name, data in files.items():
        text = json.dumps(data, indent=2, ensure_ascii=False)
        z.writestr("Spotify Extended Streaming History/" + name, text)
        open(f"{out}/loose/{name}", "w").write(text)
    z.writestr("Spotify Extended Streaming History/ReadMeFirst.pdf", "x" * 1000)
whole = open(out + "/full.zip", "rb").read()
open(out + "/cut.zip", "wb").write(whole[: int(len(whole) * 0.6)])
open(out + "/stub.zip", "wb").write(whole[:40])
open(out + "/page.zip", "w").write("<!doctype html><title>Sign in</title>")
open(out + "/empty.zip", "w").close()
open(out + "/total.txt", "w").write(str(sum(map(len, files.values())) - len(extra)))
odd = [song(1, 5.5), song(2, "x"), dict(song(3, 9), spotify_track_uri=7), dict(song(4, 9), ts=None)]
open(out + "/odd.json", "w").write(json.dumps(odd))
open(out + "/StreamingHistory_music_0.json", "w").write(json.dumps(
    [dict(endTime="2023-04-01 18:22", artistName="A", trackName="T", msPlayed=100)]))
print("exports in", out)
