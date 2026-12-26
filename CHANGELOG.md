# Changelog

## Unreleased

- `segue covers` collects a small cover for every album in the library
- `segue quality` measures how good each track really sounds, seeing through low bitrate files that were encoded again
  at a higher one, and `segue search` shows it
- `segue publish` puts the library and covers beside the music, and in a bucket, for the phone to fetch
- `segue scan` on its own scans the same directory as last time
- `segue sync` mirrors the collection to a bucket, but not when the drive is missing, and asks before deleting
- Commands using the library at the same time wait for each other rather than failing

## 0.2.0 - 2026-12-22

- `segue scan` indexes a collection, and `segue search` and `segue add` find and queue tracks from it
- `segue remote` plays the library from a url
- The player runs as a daemon that screens connect to and leave
- The player shows the playlist, with start times and keys to reorder it, and album art
- Cue points, found by `segue analyse` or set by hand, say where tracks start, stop and hand over
- Hard endings cut straight to the next track, and fading ones bring it in at full level
- Loudness is evened out between tracks
- A cart wall fires short sounds over the music
- `d` or `segue duck` dips the music to talk over it
- Tracks queued from files get cues and loudness too
- Shutting down puts the playing track back at the front of the queue

## 0.1.0 - 2026-07-31

- First version: a crossfading queue on two instances of mpv, replacing vlcraptor
