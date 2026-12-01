import { common } from '@kit.AbilityKit';
import { fileIo as fs } from '@kit.CoreFileKit';
import { resourceManager } from '@kit.LocalizationKit';
import { util } from '@kit.ArkTS';
import { logger } from '../util/Logger';

const log = logger('GeoData');
const FILES: string[] = ['geoip.dat', 'geosite.dat'];
const VERSION_FILE = 'geodata.version';
const CHUNK = 1024 * 1024;

function readRawText(rm: resourceManager.ResourceManager, name: string): string {
  const bytes = rm.getRawFileContentSync(name);
  return util.TextDecoder.create('utf-8').decodeToString(bytes).trim();
}

function readFileText(path: string): string {
  try {
    return fs.readTextSync(path).trim();
  } catch (e) {
    return '';
  }
}

// Streams a rawfile out of the HAP into dest (through dest.part, so a cut-short
// copy is never taken for a complete one).
function copyRawFile(rm: resourceManager.ResourceManager, name: string, dest: string): void {
  const raw = rm.getRawFdSync(name);
  const tmp = `${dest}.part`;
  const out = fs.openSync(tmp, fs.OpenMode.CREATE | fs.OpenMode.WRITE_ONLY | fs.OpenMode.TRUNC);
  try {
    const buf = new ArrayBuffer(CHUNK);
    let done = 0;
    while (done < raw.length) {
      const want = Math.min(CHUNK, raw.length - done);
      const n = fs.readSync(raw.fd, buf, { offset: raw.offset + done, length: want });
      if (n <= 0) throw new Error(`short read of ${name} at ${done}/${raw.length}`);
      fs.writeSync(out.fd, buf, { length: n });
      done += n;
    }
  } finally {
    fs.closeSync(out);
    rm.closeRawFdSync(name);
  }
  fs.renameSync(tmp, dest);
}

// Makes sure geoip.dat and geosite.dat from the HAP are in context.filesDir,
// the directory handed to Xray as its asset location. Copies only when the
// bundled geodata.version differs from the one installed. Returns the directory.
export function ensureGeoData(context: common.Context): string {
  const dir = context.filesDir;
  const rm = context.resourceManager;
  const bundled = readRawText(rm, VERSION_FILE);
  const installedPath = `${dir}/${VERSION_FILE}`;
  const complete = FILES.every((f: string): boolean => fs.accessSync(`${dir}/${f}`));
  if (complete && readFileText(installedPath) === bundled) {
    return dir;
  }
  const started = Date.now();
  for (const f of FILES) {
    copyRawFile(rm, f, `${dir}/${f}`);
  }
  const stamp = fs.openSync(installedPath, fs.OpenMode.CREATE | fs.OpenMode.WRITE_ONLY | fs.OpenMode.TRUNC);
  try {
    fs.writeSync(stamp.fd, bundled);
  } finally {
    fs.closeSync(stamp);
  }
  log.info('installed geodata', `version=${bundled} in ${Date.now() - started} ms`);
  return dir;
}
