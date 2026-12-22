# Video player

Use this for `CldVideoPlayer` setup, required CSS, events, refs, and known limitations.


## CldVideoPlayer — the player

Wraps the Cloudinary Video Player: v4 in next-cloudinary v7, v1.x in v6. **Required**: `width`, `height`, `src`. **Always** import the CSS once on the page (or in a layout).

```tsx
'use client';

import { CldVideoPlayer } from 'next-cloudinary';
import 'next-cloudinary/dist/cld-video-player.css';

<CldVideoPlayer
  width="1920"
  height="1080"
  src="samples/elephants"
/>;
```

- ✅ **`"use client"`**: required when you pass event handlers or refs. In v7, a player without them can also render from a Server Component. In v6, always required.
- ✅ CSS: `next-cloudinary/dist/cld-video-player.css` works in v6 and v7. v7 also accepts `next-cloudinary/cld-video-player.css`.
- ✅ Use `colors`, `fontFace`, `logo`, `poster`, `textTracks` for customization (see CldVideoPlayer configuration page).
- ✅ For event hooks: `onDataLoad`, `onMetadataLoad`, `onPlay`, `onPause`, `onEnded`, `onError` — each receives `{ player, video }`. The player exposes `player.duration()`, `player.currentTime()`, etc.
- ✅ For programmatic control, pass `playerRef` (Cloudinary player) or `videoRef` (HTML video element) refs, typed like this:

```tsx
import { useRef } from 'react';
import type { CloudinaryVideoPlayer } from 'next-cloudinary';

const playerRef = useRef<CloudinaryVideoPlayer | null>(null);
const videoRef = useRef<HTMLVideoElement | null>(null);
// <CldVideoPlayer … playerRef={playerRef} videoRef={videoRef} />
```
- ❌ **Don't** import the `cloudinary-video-player` package directly in a Next.js app — `next-cloudinary` wraps it.
- ❌ **Don't** pass event handlers or refs to `<CldVideoPlayer>` from a Server Component. Put that code in a file with `"use client"`.

## v7 notes (Video Player v4)

- **Studio posters**: a custom poster saved for a video in the Video Player Studio is shown automatically. Other saved Studio settings (colours, controls, etc.) are not applied; set them with props instead.
- **Custom CSS**: v7 moved the player from v1.x to v4. If the project styles the player with its own CSS, check that it still applies.
- **`aspectRatio` and the poster**: in next-cloudinary 7.0.0, setting `aspectRatio` without a crop mode makes the poster image fail to load; the video itself plays normally. In 7.1.1 and 7.1.2 the poster loads when `aspectRatio` is the only setting, but it still fails when `aspectRatio` is combined with a `transformation` that has settings in it (for example `effect`, `quality`, or `width`/`height` with `crop`). Don't add `aspectRatio` to a player unless the user asks for it, and if the poster matters, don't combine it with a `transformation`. Fallback if both are required: also set a crop mode, e.g. `cropMode="fill"`, which loads the poster on 7.0.0, 7.1.1 and 7.1.2. This also crops the video to that ratio. `cropMode` is in the TypeScript types from 7.1.2, so no cast is needed there; in 7.1.1 it isn't typed, so it needs a cast.
