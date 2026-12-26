# Segue

A crossfading queueing daemon for [mpv](https://mpv.io) - kind of like `mpd` but nowhere near as flexible or
useful.

A *segue* is the radio and DJ term for a transition where one track fades into the next, which is the whole
point of this thing.

The player daemon starts two instances of mpv and uses those to play any tracks placed in the queue.

Why two instances? mpv doesn't support crossfading between tracks, so this crossfades by starting the other
mpv instance playing the next track and adjusting the volume of both.

This is a rewrite of [vlcraptor](https://github.com/markryall/vlcraptor), which did the same thing with two
copies of the VLC desktop app. mpv is a better fit: it's a headless binary rather than a `.app` bundle, it
speaks JSON over a unix socket instead of a line oriented telnet interface, and it runs anywhere rather than
only where VLC happens to be installed in `/Applications`.

## Installation

`brew install mpv` (or your platform's equivalent) - segue looks for `mpv` on your `PATH`, and needs 0.38 or later.

`brew install ffmpeg` is required by the `queue` command for extracting tags to place in the queue, and by
the player for pulling album art out of a track.

`brew install terminal-notifier` is optional depending on whether you want notifications when new tracks
start. Notifications carry the album art where the track has any.

This gem can be installed with `gem install segue`.

## Usage

Running `segue` without any parameters will list the available subcommands.

### Player

Run `segue player` in a shell session.

The player is two parts: a daemon in the background that owns the two mpv instances and does the playing, and
a screen that shows what it's doing. `segue player` starts the daemon if it isn't already running, then
connects to it. Leaving the screen with 'q' leaves the music playing - run `segue player` again, in any
terminal, to pick it back up - and 'Q' (or `segue shutdown`) stops the daemon too. Several screens can be
connected at once, and closing the terminal or a crash in the screen doesn't stop the music.

Shutting down fades the music out and puts the track that was playing back at the front of the queue (along with
one already lined up to cut in after it), so it plays first, from the top, next time.

The daemon listens on a socket in `SEGUE_HOME` and writes anything it has to say to `player.log` beside it.
`segue daemon` runs it in the foreground instead, which is handy for watching what it does.

The screen takes over the display in that terminal, drawing with ANSI escapes rather than curses - which is
what lets it show the album art beside the track, in any terminal that speaks the kitty graphics protocol
(ghostty, kitty and wezterm all do). In a terminal that doesn't, or one too narrow to fit it, the art is simply
left out.

Pause with ' ', stop with 's', play (resume) with 'p' and skip with 'n'. '?' shows every key over the playlist,
a group to a line, and '?' or escape puts the playlist back - keys still work while it's up, so they can be
tried with it in view.

Below what's playing is the playlist: everything still queued, with each track's length and - while the player
is going to carry on by itself - the time it's due to start, with crossfades taken off. The header sums it up
with the total length and when the playlist runs out.

Pick a track with 'j' and 'k' (or the arrow keys), move it up or down the running order with 'K' and 'J', and
take it out with 'x'. The positions shown are the same ones `segue remove` and `segue swap` take, and changes
made from another shell show up in the player straight away.

### Indexing a collection

`segue scan /Volumes/music` walks a directory, reads the tags out of every audio file below it and records them
in an index at `~/.segue/library.db`.

The first run is slow, because reading tags means running ffmpeg over every file. Later runs only read the
files whose size or modification time has changed, so a rescan of an unchanged collection takes seconds.

Tracks are keyed by their path relative to the directory that was scanned, rather than by their absolute path
- which is also how an object store holds them, so the index stays meaningful when the files themselves are
somewhere other than the drive they were scanned from. The directory is remembered, so `segue scan` on its own does
the same one again.

An interrupted scan costs nothing: the index is updated in place as the walk proceeds, and tracks whose files
have gone away are only dropped once a scan has finished walking.

### Searching the index

`segue search aphex sel` lists indexed tracks matching every word given, against artist, album, title and album
artist. Words match on their start, so part of a name is enough.

Each line begins with the track's library id, which is what `segue add` takes.

### Queueing from the index

`segue add 4f0 4f2` queues tracks by their library id, in the order the ids are given.

Ids are written in base 36 to keep them short, and a run of them can be given as a range - `4f0-4f9`, or just
`4f0-9`, since the end of a range only has to carry the digits that differ from its start. Queueing an album is
usually `segue search` followed by one range.

Tags come from the index rather than from the file, so this doesn't touch the drive the music is on.

### Cue points

A track from the library can carry marks that say how it's played on air:

| Mark | Command name | What it does |
| --- | --- | --- |
| cue in | `in` | where playback starts, skipping silence or a count-in |
| intro | `intro` | where the vocal comes in - the player counts down to it so you can talk over the intro |
| start next | `next` | where the next track starts, in place of five seconds before the end |
| outro | `outro` | where the ending starts, counted down the same way |
| cue out | `out` | where playback stops, trimming trailing silence |

`segue cue 4f0` shows a track's marks, `segue cue 4f0 intro 0:14.5` sets one and `segue cue 4f0 intro off`
clears it. Times are seconds or minutes and seconds, with fractions if you want them.

Marks can be set as the track plays, which is the easiest way to get them right by ear. In the player, `m` then
a key marks the playing track where it has got to - `i` in, `t` intro, `n` next, `o` outro, `u` out - and `M`
then the same key clears a mark set by hand. `segue mark intro` and `segue unmark intro` do the same from another
shell. The mark takes effect at once, so marking the cue out stops the track there, and the player shows the
playing track's marks beneath it.

A start-next mark at the very end - within a second of cue out - means the next track starts as this one stops,
and that handover is a cut rather than a crossfade: the next track comes in at full volume with no gap, which is
what a song that stops dead wants. With crossfading turned off every track is followed that way, so an album
plays back to back without gaps.

A start-next mark short of the end means the track fades out by itself from there, so the next track comes in at
full volume straight away rather than being faded up from nothing, which would swallow its opening. What's left of
the old track's fade is taken down to its cue out underneath it. A track with no start-next mark gets an even
five second crossfade, and so does a skip, whatever the ending. Every fade moves in small steps, so it's a slope
rather than a staircase.

`segue analyse` listens to every track in the index that it hasn't listened to yet, and works out the marks from
how loud the track is along the way: cue in past any leading silence, cue out before any trailing silence, and
start next where a fading ending drops well below the body of the track (never more than ten seconds before the
end) - or right at the end for a track that stops dead, so it cuts. `segue analyse 4f0-4f9` listens to just those
tracks again. A mark set by hand always wins over one it found, and clearing the hand-set one brings the found one
back.

It has to decode every track from end to end, so a whole collection takes hours. It runs one ffmpeg per core,
writes each track as it finishes, and picks up where it left off when run again, so it's fine to stop it with
ctrl-c. A track whose file has changed since is listened to again.

It only ever reads the collection from where it was scanned - never from a remote one, since listening means
reading every byte - and does nothing when that isn't there, so run it with the drive attached. A track that
can't be found is left for the next run rather than marked as done.

Tracks queued from files with `segue queue` rather than from the library are listened to by the player itself,
in the background, one at a time: the playing track first, then the queue in order. A listen takes about a second,
so everything queued has its marks and loudness long before its turn - even the first track picks up its loudness
and its ending a moment after it starts, and only its cue in comes too late to use. What it hears is kept in
`~/.segue/files.db` by path, and heard again if the file changes. Files that aren't on this machine are never read.

The same listen measures how loud each track is (its EBU R128 integrated loudness, and its peak), so tracks from
different eras and masters can be played at about the same level - see `segue loudness` below.

Marks are kept in the index against the track rather than in the queue, so a rescan leaves them alone, and one
set while a track is waiting in the queue still counts when it plays. The playlist's start times and lengths
come from them too. Tracks queued from a path rather than from the index have no marks.

### Audio quality

`segue quality` measures how good each track in the index really sounds, and `segue search` then shows it at the end
of each line: `lossless`, or the bitrate it sounds like, in red below 160k and yellow below 192k.

That isn't always the bitrate a file claims. An mp3 encoder cuts off the highest frequencies, lower for a lower
bitrate, and encoding the result again at 320k can't bring them back - so a sharp edge in the spectrum gives away
what a file used to be. It can miss one in music with little treble to cut, and old recordings that fade out gently
up there are taken at their word.

It listens to half a minute from the middle of each track, so it needs the drive attached. It can be stopped and run
again to carry on.

### Mirroring the collection

`segue sync b2:my-music` makes a bucket match the collection with rclone, and remembers where for next time. That
includes deleting what is no longer on the drive, so it lists what would go and asks first.

It won't run at all when the drive isn't connected: the directory has to be there, and so do most of the tracks in the
index. After clearing out a lot at once, run `segue scan` first so the index knows.

### Publishing the library

`segue publish` puts a copy of the index and the covers in a hidden `.segue` directory in the collection, where
[segue on a phone](https://github.com/markryall/segue-ios) looks for them. Mirroring the drive to a bucket with
`segue sync` takes them along with the music.

`segue publish b2:my-music` uploads them straight away as well, and remembers where for next time (`segue publish off`
forgets). It only ever changes `.segue` in the bucket. Sync the music first, so the phone isn't told about tracks that
haven't arrived.

### Covers

`segue covers` collects a small cover for every album in the index into `~/.segue/covers.db`, from the art embedded in
its tracks or a cover kept beside them. An album is the tracks in a folder that share an album tag. The player finds
its own art as it plays, so this is only for other things that want to show the collection, such as
[segue on a phone](https://github.com/markryall/segue-ios).

It needs the drive attached. Run again, it only looks at albums that have changed or have no cover yet.

### Carts

A cart is a short sound fired with a single key over whatever is playing - a station id, a sting, a jingle, a
bed to talk over. Carts play on mpv instances of their own, so they never touch the queue or the crossfades, and
several can play at once.

Carts come in sets, one yaml file each in `~/.segue/carts`, in the order of their file names:

```yaml
name: Friday night
carts:
  "1": { file: ids/station-id.mp3, label: Station ID }
  "2": { file: stings/whoosh.mp3, label: Sting }
  "0": { file: beds/talk.mp3, label: Talk bed, loop: true }
```

Keys are the digits 1 to 0, a file is found relative to the set unless it's absolute, and a cart can be just a
file name, labelled after it. Edits are picked up within a couple of seconds, with nothing to restart.

In the player, a digit fires that cart in the current set and the same digit again stops it - which is how a
looping bed ends. `[` and `]` move between sets. The line above the playlist names the current set and shows
each cart playing with the time it has left.

`segue carts` puts the whole wall on a screen of its own - two rows of five boxes laid out like the number row,
each with its key, label and length, lit up with a countdown while it plays and flagged if its file is missing.
Run it in a pane beside the player, or on another screen: only the cart keys and `q` work there, so nothing
pressed at the wall can touch what's on air, and leaving it leaves the music and the carts playing.

`segue cart` lists the current set, `segue cart 3` fires cart 3, and `segue cart next` or `segue cart prev`
moves between sets - so a macro pad or a stream deck can fire carts too.

### Playing a collection that isn't on this machine

The index keys every track by its path relative to the directory that was scanned, which is also how object
stores hold them. Anything serving that same tree over http can be played from directly - mpv loads a url
exactly as it loads a file, so the crossfade doesn't know the difference.

[rclone](https://rclone.org) is the easiest way to put one in front of a collection. It speaks to most places
music might be kept - Backblaze B2, Amazon S3 and the other S3 compatible stores, Google Drive, Dropbox, an
sftp host, or a directory on another machine:

    rclone serve http remote:collection --addr localhost:8080 --vfs-cache-mode full --vfs-cache-max-size 20G

    segue remote http://localhost:8080

`segue remote off` goes back to playing from local files, and `segue remote` on its own says which it is doing.

Whatever serves the collection has to expose it under the same relative paths the index was built from:
scanning a directory and serving that same directory is what makes a key like `Artist/Album/01 Track.flac`
resolve at both ends. Scan while the collection is attached, play from the url once it isn't.

Configuring a cache on that server is worth it. Crossfading opens the next track five seconds before the
current one ends, which is not long to open a connection and buffer over it - so segue reads the start of the
next track, and warms its album art, while the current one is still playing. A cache is what turns that into a
track already sitting on local disk by the time the fade starts.

Nothing in segue authenticates. `rclone serve` is expected to be listening on localhost, holding the
credentials itself, which keeps them out of segue and out of the urls handed to mpv.

Tracks queued from a path rather than from the index are always played from where they sit, so a remote
collection and a one-off local file can share a queue.

### Adding tracks to the queue

`segue queue folder_containing_audio_files audio_file.mp3` will place any number of audio files in the queue
and the player should immediately start playing the first track.

### Viewing queue contents

`segue list` will list currently queued tracks with an estimated start time if the player is currently running
and playing a track.

### Managing queue

`segue clear` will clear all queued tracks.

`segue remove 2` will remove the queued track at index position 2.

`segue swap 2 4` will swap the tracks at index positions 2 and 4.

### Media controls

`segue pause` will pause, `segue stop` will stop and `segue play` will resume.

`segue skip` will fade out the current track and start the next one (unless the queue is empty).

### Talking over the music

`d` in the player (or `segue duck` from another shell) dips the music so you can talk over it, and the same key
brings it back up. While it's down the player shows `▼ ducked` beside the status. It stays down through a
crossfade or a new track until you bring it back, so a transition mid-link doesn't blast the next song in at
full volume.

The dip is 12dB over half a second by default. `duck_db` and `duck_seconds` in `~/.segue/preferences.yml`
change it. It's set in decibels because mpv's volume is cubic: half volume on mpv is 18dB down, not 6.

### Optional features

A number of features can be turned on/off while the player is running that will determine certain behaviour:

`segue autoplay off` will cause the player to stop and politely wait after the current track has finished.
`segue autoplay on` and tracks will start playing again.
`a` in the player flips it either way.

`segue crossfade off` will turn off crossfading so new tracks will start once the previous one is completely
finished.

`segue loudness off` will play every track at the level it was mastered at. Otherwise each track that
`segue analyse` has measured is turned up or down to sound as loud as the rest: to -16 LUFS by default, or
`segue loudness -14` for another target, and `segue loudness on` to go back to -16. A quiet track is only turned up
as far as its peak allows, so it never clips, and a track not measured yet plays as it is. From another shell the
change takes effect from the next track; `l` in the player flips it for the playing track at once, which is the way
to hear what it's doing, and keeps whatever target was set. The header shows `+loudness` with the playing track's
gain beside it, `-6.5dB` say.

`segue scrobble on` will turn on last.fm scrobbling - you will require your own application api key and secret
to enable this.

## Configuration

| Variable | Default | Purpose |
| --- | --- | --- |
| `SEGUE_HOME` | `~/.segue` | Where preferences, history and the queue are kept |
| `SEGUE_MPV` | `mpv` | The mpv executable to launch |

Keeping all state under one directory means segue can be run alongside vlcraptor (or a second copy of itself,
with a different `SEGUE_HOME`) without the two fighting over the same queue.

## Development

After checking out the repo, run `bin/setup` to install dependencies. Then, run `rake spec` to run the tests.
You can also run `bin/console` for an interactive prompt that will allow you to experiment.

The mpv IPC client is covered by specs that talk to a fake mpv over a unix socket, so the test suite does not
require mpv to be installed.

To install this gem onto your local machine, run `bundle exec rake install`. To release a new version, update
the version number in `version.rb`, and then run `bundle exec rake release`, which will create a git tag for
the version, push git commits and the created tag, and push the `.gem` file to
[rubygems.org](https://rubygems.org).

## Contributing

Bug reports and pull requests are welcome on GitHub at https://github.com/markryall/segue.
