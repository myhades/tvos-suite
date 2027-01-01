import { readFileSync } from 'node:fs';
import { execFileSync } from 'node:child_process';
import { fileURLToPath } from 'node:url';

const cwd = fileURLToPath(new URL('../../assets/ui/launcher/', import.meta.url));
const logo = readFileSync(cwd + 'logo.svg', 'utf8');
// webOS supplies the panel silhouette. Extend the base color to its edges.
const panel = logo.replace(/<g id="tile">[\s\S]*?<\/g>/,
    '<rect width="256" height="256" fill="url(#base)"/>');
if (panel === logo) throw new Error('Missing app mask');

function render(svg, size, file) {
    execFileSync('magick', ['-background', 'none', 'svg:-', '-resize', size + 'x' + size,
        '-strip', '-define', 'png:exclude-chunks=date,time', 'PNG32:' + file], { cwd, input: svg });
}
render(panel, 80, 'icon.png');
render(panel, 130, 'icon-large.png');
render(logo, 400, 'app-icon-large.png');
