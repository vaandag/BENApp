# BEN image and video moderation deployment

This feature checks image and video uploads on the API server before the file is
made available through the protected media route. It does not change the Flutter
presentation, map renderer, feed layout, or navigation.

## Required production configuration

Install FFmpeg and FFprobe on the API host. On Ubuntu:

```bash
sudo apt-get update
sudo apt-get install -y ffmpeg
command -v ffmpeg
command -v ffprobe
```

Configure the PHP-FPM / web-server process environment (not the Flutter app,
not a public JavaScript bundle, and not a committed repository file):

```ini
OPENAI_API_KEY=your-server-side-secret
BEN_MEDIA_MODERATION_REQUIRED=1
BEN_MEDIA_VISION_MODEL=gpt-5.4-mini
BEN_MEDIA_MODERATION_MODEL=omni-moderation-latest
BEN_FFMPEG_BINARY=/usr/bin/ffmpeg
BEN_FFPROBE_BINARY=/usr/bin/ffprobe
```

Use your server's actual FFmpeg paths. Keep the API key in a secret store or a
root-readable service environment file; never commit it. Restart the PHP-FPM
pool / application service after changing environment values and verify that
the API worker can read them.

The production default is fail-closed. If the API key, moderation endpoint,
video tooling, or a valid classifier result is unavailable, image/video upload
is rejected temporarily rather than silently published. Do not set
`BEN_MEDIA_MODERATION_REQUIRED=0` in production.

## Current policy and processing

- Still images are checked first by the BEN visual-policy pass for explicit
  sexual nudity/pornography, intentionally displayed bodily waste (including
  feces/urine), and graphic severe violence. A second standard moderation pass
  checks the sexual and graphic-violence categories.
- A clear violation is rejected. Ambiguous or uncertain results are not
  published; the file is moved to a private quarantine folder and appears in
  the existing admin moderation screen under Fotoğraf / video. Admin previews
  are authenticated, and only admins can approve or reject a quarantined item.
- Videos must be 60 seconds or shorter. FFprobe reads the duration, FFmpeg
  extracts one frame per second across the accepted clip, and every extracted
  frame is checked in batches. If frame extraction or any moderation call fails,
  the video is not published.
- Audio uploads are outside this image/video moderation feature.
- Automatically approved files are moved into private media storage only after
  an allow decision. Uncertain files remain in the separate private quarantine
  directory until an administrator decides. An approved quarantined file is
  promoted only after its SHA-256 and MIME type are rechecked. The memory-create
  API independently verifies that the attached media belongs to the
  authenticated user and has an approved moderation record.

This is an automated screening layer, not a guarantee that every violation will
be recognized. One sample per second can miss a brief visual change between
sampled frames; future video hardening should add denser/adaptive sampling and
a queued worker for long-running uploads.

## Privacy and child-safety limitations

Image bytes and sampled video frames are sent from the BEN API server to the
configured OpenAI API endpoints for classification. The Responses visual-policy
request sets `store=false`; the standard Moderations endpoint is used only for
classification. Update BEN's privacy notice, terms, and user-facing media
disclosures before enabling this feature for production accounts.

The general moderation endpoint is not a dedicated CSAM image classifier and
must not be represented as one. Do not submit known or suspected child sexual
abuse material to the general-purpose moderation endpoint. Until BEN has an
approved specialist child-safety workflow and escalation process, uncertain
potentially minor-related sexual content must remain unpublished and be handled
under the platform's formal safety/legal process.

## CI and local development

The quality workflow uses a mocked moderation transport and does not require a
real API key. Tests explicitly set `BEN_MEDIA_MODERATION_REQUIRED=0` only for
the opt-out case. Production behavior remains fail-closed by default.
