# Adding clips to the feed

The feed plays every video in the folder you pick in the app's settings. Any folder works, but an iCloud Drive folder is the easiest: put files there from a Mac and they sync to the phone.

## Downloading clips

[yt-dlp](https://github.com/yt-dlp/yt-dlp) can download clips from most video sites. On macOS, its standalone binary needs no install:

```bash
curl -fsSL https://github.com/yt-dlp/yt-dlp/releases/latest/download/yt-dlp_macos -o /tmp/yt-dlp && chmod +x /tmp/yt-dlp
```

Put one URL per line in `links.txt`, then run:

```bash
/tmp/yt-dlp --ignore-config --no-progress --socket-timeout 12 --retries 1 --sleep-requests 0.6 \
  -S 'vcodec:h264,res,acodec:aac' --merge-output-format mp4 \
  -a links.txt -P <feed folder> --download-archive archive.txt -o '%(id)s.%(ext)s'
```

- Files are named by the video's ID, so a link's ID shows whether it is already downloaded.
- Test one link first (`--max-downloads 1`), then run the batch.

## Video format

Use H.264 clips: VP9 and AV1 load unreliably on iPhone. `-S` above prefers H.264, but when a video has no H.264 version yt-dlp still saves VP9 or AV1. Check a file with:

```bash
ffprobe -v error -select_streams v:0 -show_entries stream=codec_name -of csv=p=0 <file>
```

Convert anything that isn't `h264`, keeping the file name:

```bash
ffmpeg -i in.mp4 -c:v libx264 -crf 20 -pix_fmt yuv420p -vf "scale=-2:'min(ih,1920)'" -c:a aac -movflags +faststart out.mp4
```
