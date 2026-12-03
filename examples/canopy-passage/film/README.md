# Canopy Passage film

The 30-second film follows the rainforest trail through the sanctuary to the waterfall, then returns to the basin by moonlight. The edit uses six camera moves recorded in the game and a stereo mix of the original forest and waterfall recordings.

## Edit and export

Open this directory as a project in HyperFrames. The main timeline is in `index.html` and the end title is in `compositions/night-title.html`. The six shots and stereo mix are included in `assets/`.

```sh
npx hyperframes preview film
npx hyperframes render film --fps 30 --output "film/renders/Canopy Passage.mp4"
```

## Change the camera moves

From the game root, install the npm dependencies with `npm ci`. Set `FILM_CHROME` to the full path to Chrome or Chromium. Install FFmpeg on `PATH` or set `FILM_FFMPEG` to its full path.

- Edit `shots.mjs`. The camera tuples are trail distance, lateral offset and eye height in metres, yaw and pitch in radians, and vertical field of view in degrees. A target overrides yaw and pitch for shots that track a point.
- Run `node film/capture.mjs --scout` to check three frames per shot in `review/output/film-scout/`. Run `node film/capture.mjs` to regenerate the footage, or pass shot names to regenerate just those shots.
- For the delivered footage settings, set `FILM_WIDTH=1600`. Set `FILM_GPU=native` on Windows to use Direct3D graphics acceleration.
- Run `node film/mix.mjs` to rebuild the mix from the two WAV recordings in `review/reference/`.
