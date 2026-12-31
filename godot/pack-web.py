#!/usr/bin/env python3
"""Folds Godot's web export into one HTML file that plays from a link or a double-click.

Usage: pack-web.py <export folder> <output file>
"""
import base64
import gzip
import pathlib
import sys

# Hands Godot the embedded files wherever it would download them.
LOADER = """
const find = (url) => document.getElementById(String(url).split('/').pop());
const unpack = async (file) => {
	const packed = await download('data:;base64,' + file.textContent);
	return new Response(packed.body.pipeThrough(new DecompressionStream('gzip')), { headers: { 'Content-Type': file.dataset.type } });
};
const download = window.fetch.bind(window);
window.fetch = (url, options) => (find(url) ? unpack(find(url)) : download(url, options));
if (window.AudioWorklet) {
	const addModule = AudioWorklet.prototype.addModule;
	// Not a blob, which Chrome refuses on a page opened from disk.
	AudioWorklet.prototype.addModule = async function (url, options) {
		const file = find(url);
		return addModule.call(this, file ? 'data:text/javascript,' + encodeURIComponent(await (await unpack(file)).text()) : url, options);
	};
}
"""
TYPES = {".wasm": "application/wasm", ".pck": "application/octet-stream", ".js": "text/javascript"}
START = '<script src="index.js"></script>'


def pack(folder: pathlib.Path) -> str:
    html = (folder / "index.html").read_text()
    if html.count(START) != 1:
        sys.exit("Godot's page has changed: can't find where it loads index.js")
    engine = (folder / "index.js").read_text().replace("</script", "<\\/script")
    embedded = ""
    for file in sorted(folder.iterdir()):
        if file.suffix == ".png":
            html = html.replace(file.name, "data:image/png;base64," + base64.b64encode(file.read_bytes()).decode())
        elif file.suffix in TYPES and file.name != "index.js":
            data = base64.b64encode(gzip.compress(file.read_bytes(), mtime=0)).decode()
            embedded += f'<script type="text/plain" id="{file.name}" data-type="{TYPES[file.suffix]}">{data}</script>\n'
    return html.replace(START, f"{embedded}<script>{LOADER}</script>\n<script>{engine}</script>")


if __name__ == "__main__":
    pathlib.Path(sys.argv[2]).write_text(pack(pathlib.Path(sys.argv[1])))
