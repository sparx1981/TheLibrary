import { spawnSync } from 'node:child_process';
import { mkdirSync } from 'node:fs';
import { fileURLToPath } from 'node:url';

const reference = file => fileURLToPath(new URL('../review/reference/' + file, import.meta.url));
const output = fileURLToPath(new URL('assets/field-mix.wav', import.meta.url));
mkdirSync(new URL('assets/', import.meta.url), { recursive: true });

const mix = [
  '[0:a]atrim=start=0.35:end=12.75,asetpts=PTS-STARTPTS,afade=t=in:d=0.3,afade=t=out:st=10.4:d=2,volume=1.35[woods]',
  '[0:a]atrim=start=2.5:end=11.1,asetpts=PTS-STARTPTS,afade=t=in:d=1.4,afade=t=out:st=4.7:d=3.9,volume=0.72,adelay=10500:all=1[bed]',
  '[0:a]atrim=start=12.45:end=25.35,asetpts=PTS-STARTPTS,afade=t=in:d=4.1,afade=t=out:st=10.7:d=2.2,volume=0.82,adelay=12600:all=1[water]',
  '[1:a]atrim=start=17.8:end=25.6,asetpts=PTS-STARTPTS,afade=t=in:d=2.5,afade=t=out:st=6.1:d=1.7,volume=0.72,adelay=22200:all=1[moon]',
  '[woods][bed][water][moon]amix=inputs=4:duration=longest:normalize=0:dropout_transition=0,alimiter=limit=0.84:level=false:latency=true[mix]'
].join(';');

const ffmpeg = process.env.FILM_FFMPEG || 'ffmpeg';
const result = spawnSync(ffmpeg, [
  '-hide_banner', '-loglevel', 'error', '-y',
  '-i', reference('sound-final.wav'), '-i', reference('nocturnal-field.wav'),
  '-filter_complex', mix, '-map', '[mix]', '-t', '30', '-ar', '48000', '-c:a', 'pcm_s16le', output
], { stdio: 'inherit' });
if (result.error) throw result.error;
if (result.status !== 0) process.exit(result.status ?? 1);
