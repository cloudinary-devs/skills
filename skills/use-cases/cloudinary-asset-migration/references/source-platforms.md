# Getting the original sources off a video platform

The governing rule, before any per-platform detail:

> **Never ingest what the website delivers.** A page serves a player embed
> (an `<iframe>`, not a file) backed by transcoded adaptive renditions. Ingest
> that and Cloudinary transcodes a transcode: quality is permanently capped
> below the original, every derived variant inherits the loss, and no
> transformation can recover it. The master exists only in the source
> platform's catalogue or the customer's own storage.

Scraping a `.m3u8` or a progressive rendition off the live page is the failure
this whole file exists to prevent. It *looks* like a successful migration.

## What each platform allows

Researched from each vendor's documentation in September 2026 and re-checked
in November 2026, not tested against a live account. Endpoints change; treat
the shape as durable and re-check the specifics for the account in front of
you.

| Platform | Original retrievable? | Route |
| --- | --- | --- |
| Wistia | Yes, cleanest | Data API `medias#show` → `assets[]` → `type: "OriginalFile"` |
| Brightcove | Yes, **not** via the obvious endpoint | Social Syndication API MRSS feed, `fetch_digital_master: true` → `asset.digital_master.url` |
| Vimeo | Only if the account kept source files | Video endpoint (paid plan, `video_files` scope): the `download` entry with `quality` `source` |
| YouTube | **No** | No API path. Google Takeout, or the customer's masters |

### Wistia

`GET https://api.wistia.com/v1/medias/{hashed_id}.json` returns an `assets`
array. The one you want is `type: "OriginalFile"`: Wistia documents it as the
source media that was uploaded, never used for playback, and used only as the
blueprint for the streaming encodes. Every other asset type
(`Mp4VideoFile`, `HdMp4VideoFile`, `IPhoneVideoFile`, …) is a rendition.

Append `?disposition=attachment` to download rather than stream.

Originals are much larger than the streaming assets. Expect the bandwidth.

### Brightcove: the trap

The intuitive endpoint is wrong:

```
GET https://cms.api.brightcove.com/v1/accounts/{account}/videos/{id}/sources
```

That returns **transcoded renditions**, not the master. It succeeds, it looks
right, and it is exactly the mistake the rule above warns about. (For DRM'd
content the equivalent is `/clear_sources`, still renditions.)

Masters come from a different API entirely. Create an MRSS syndication:

```
POST https://social.api.brightcove.com/v1/accounts/{account}/mrss/syndications
     { "type": "universal", "fetch_digital_master": true }
```

then read `asset.digital_master.url` from the feed. Template changes take up to
10 minutes to appear, and feeds over 100 items need the `offset` parameter.

**The master may legitimately not exist.** Brightcove documents two cases: a
custom ingest profile configured not to store masters, and customers who
deleted masters to save storage cost. Neither is recoverable by retrying; fall
back to asking the customer for their own copy, and if there is none, say so
rather than quietly ingesting a rendition.

**From Cloudinary Professional Services' Brightcove migrations** (project
experience, not Brightcove's docs):

- Master URLs are signed and expire, so fetch each one just before uploading it
  rather than queuing a batch of URLs.
- Pace Brightcove API calls at about 6 to 8 requests per second. Its 429
  responses carry no `Retry-After` header.
- To check a signed URL, send a `GET` with `Range: bytes=0-0`. `HEAD` returns
  403.
- Captions, posters, and thumbnails are separate assets. Migrate them alongside
  the video, and keep the video-to-caption links in the mapping.
- DRM-protected content needs its own plan. Ask before attempting it.

### Vimeo

**Vimeo stores the original only when the account keeps source files.** Its
"Keep source video files" setting needs a paid plan, and Vimeo warns that
source files may be deleted, unrecoverably, when the subscription ends or the
setting is turned off. Source files from API pull uploads (Dropbox, Google
Drive, OneDrive) made before September 2016 can't be downloaded at all. So:

- Ask whether the setting was on, and since when. Videos without a stored
  source have only transcodes on Vimeo; ask the customer for their own masters.
- If the account is being cancelled, migrate (or download the sources) before
  the subscription ends, not after.

File links need a paid plan and a token with the `public`, `private`, and
`video_files` scopes. Without them, `files` and `download` are absent rather
than an error. Three fields can appear on the video response, and they are not
equivalent:

| Field | Expiry | What it is |
| --- | --- | --- |
| `play` | 24h | playback-optimized; for third-party players |
| `files` | none | renditions with dimensions/size metadata |
| `download` | 24h, with an expiry time per link | attachment-headed download links |

All three are redirect links to CDN locations that expire every few hours, so
use each link exactly as returned, and read its `expires` value from the
response rather than assuming one.

**Vimeo's Video File reference marks the source file:** its `quality`,
`rendition`, and `type` fields each have a `source` value. Use the `download`
entry whose `quality` is `source`, and confirm it (resolution, bitrate, and
size against what the customer says they uploaded, and `ffprobe` the file). If
`download` is present but has no `source` entry, record the video as having no
original on Vimeo. If no video returns `download`, check the token's scopes and
the plan before concluding anything. Never fall back to the largest rendition
without asking.

**Captions:** the API has text track methods per video (see the Videos section
of the API reference). Vimeo requires a personal access token generated by the
video's owner to read them.

### YouTube: a hard stop

The YouTube Data API **cannot download source files**. There is no documented
scope, endpoint, or parameter for it. An agent cannot resolve this by trying
harder.

YouTube Studio downloads are MP4s at 720p or 360p, so they're renditions too.
The owner path Google documents is **Google Takeout**, which exports all the
videos an account uploaded. Google's help page doesn't say the files are the
originals; a 2012 TechCrunch report says Takeout returns them as uploaded, so check
what comes back (`ffprobe`) against what the customer expects. Takeout builds
an account-wide export rather than per-video downloads, and it is a human
action either way.

Caption tracks can be downloaded with the Data API's `captions.download`
method, by a user with permission to edit the video. Pass `tfmt=vtt` to get
WebVTT.

So for YouTube: ask for the customer's masters first, and offer Takeout as the
fallback. Never substitute a scraped rendition.

## Cross-cutting

**URLs expire.** Vimeo `play`/`download` are 24h (read each link's expiry),
Wistia and Brightcove CDN locations have their own TTLs, and Brightcove feed
templates lag ~10 minutes. Fetch and upload promptly; do not collect a list of
URLs now to ingest tomorrow.

**Prefer download-then-upload over Cloudinary remote fetch.** These URLs are
authenticated, expiring, or both, so a URL handed to Cloudinary can fail or
expire before it's fetched. Downloading locally first works on every
destination.

**Verify what you got.** `ffprobe` the downloaded file before uploading:
resolution, bitrate, and whether an audio stream exists at all. That last one
decides whether transcription and chaptering can work; see the async failure
modes in the cloudinary-video skill's gotchas.

## Sources

- Wistia, Asset URLs: https://docs.wistia.com/docs/asset-urls
- Brightcove, Download Video Masters: https://apis.support.brightcove.com/social-syndication/getting-started/download-video-masters.html
- Brightcove, CMS API download links: https://apis.support.brightcove.com/cms/code-samples/cms-api-sample-download-links.html
- Vimeo, About video file download links from the API: https://help.vimeo.com/hc/en-us/articles/12427806914577-About-video-file-download-links-from-the-API
- Vimeo, Video File response reference: https://developer.vimeo.com/api/reference/response/video-file
- Vimeo, Store your source files on Vimeo: https://help.vimeo.com/hc/en-us/articles/46427284891537-Store-your-source-files-on-Vimeo
- Vimeo, transcripts and text tracks via the API: https://help.vimeo.com/hc/en-us/articles/17480150130833-How-to-access-and-download-video-transcripts-via-API
- YouTube Help, Download YouTube videos that you've uploaded: https://support.google.com/youtube/answer/56100
- YouTube Data API, captions.download: https://developers.google.com/youtube/v3/docs/captions/download
- Google Takeout / YouTube original files (2012 report): https://techcrunch.com/?p=660785
