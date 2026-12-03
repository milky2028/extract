// Run: node --test test/   (uses dist/extract.node.js)
import { test } from 'node:test';
import assert from 'node:assert/strict';
import { createHash } from 'node:crypto';
import { execFileSync } from 'node:child_process';
import { mkdtempSync, mkdirSync, readFileSync, writeFileSync } from 'node:fs';
import { tmpdir } from 'node:os';
import { join } from 'node:path';

const { default: init } = await import('../dist/extract.node.js');
const wasm = await init();

const sha1 = (data) => createHash('sha1').update(data).digest('hex');

/** Reads every file entry the way web-reader-v2 does: copy the archive into the heap first. */
function readAll(path) {
	const data = readFileSync(path);
	const pointer = wasm._malloc(data.length);
	wasm.HEAPU8.set(data, pointer);
	const archive = wasm.open_archive(pointer, data.length);
	const entries = new Map();
	try {
		assert.notEqual(archive, wasm.ENTRY_ERROR, 'open failed');
		for (;;) {
			const entry = wasm.get_next_entry(archive);
			if (entry === wasm.END_OF_FILE) break;
			assert.notEqual(entry, wasm.ENTRY_ERROR, 'bad entry');
			if (!wasm.entry_is_file(entry)) continue;
			const size = wasm.get_entry_size(entry);
			const buffer = wasm.read_entry_data(archive, entry);
			entries.set(wasm.get_entry_name(entry), wasm.get_buffer(buffer, size).slice());
			wasm.free_buffer(buffer);
		}
	} finally {
		if (archive !== wasm.ENTRY_ERROR) wasm.close_archive(archive);
		wasm._free(pointer);
	}
	return entries;
}

function makeFixture() {
	const dir = mkdtempSync(join(tmpdir(), 'extract-test-'));
	const src = join(dir, 'src');
	const files = {
		'Chapter 1/01.jpg': Buffer.concat([Buffer.alloc(300_000, 1), Buffer.from(createHash('sha512').update('a').digest())]),
		'Chapter 2/01.jpg': Buffer.concat([Buffer.alloc(300_000, 2), Buffer.from(createHash('sha512').update('b').digest())]),
		'cover.png': Buffer.from('tiny file that compresses well '.repeat(40))
	};
	for (const [name, data] of Object.entries(files)) {
		mkdirSync(join(src, name, '..'), { recursive: true });
		writeFileSync(join(src, name), data);
	}
	const names = Object.keys(files);
	execFileSync('zip', ['-q', '-0', join(dir, 'stored.zip'), ...names], { cwd: src });
	execFileSync('zip', ['-q', '-9', join(dir, 'deflate.zip'), ...names], { cwd: src });
	execFileSync('zip', ['-q', '-9', '-Z', 'bzip2', join(dir, 'bzip2.zip'), ...names], { cwd: src });
	writeFileSync(join(dir, 'garbage.cbz'), Buffer.alloc(4096, 7));
	return { dir, files };
}

const { dir, files } = makeFixture();

// deflate and bzip2 only work when libarchive was configured with zlib and bzip2
// (scripts/build-libarchive.sh); before that, their entries came back as garbage.
for (const kind of ['stored', 'deflate', 'bzip2']) {
	test(`${kind} zip entries round-trip byte for byte, including same-named files in different folders`, () => {
		const entries = readAll(join(dir, `${kind}.zip`));
		assert.deepEqual([...entries.keys()].sort(), Object.keys(files).sort());
		for (const [name, data] of Object.entries(files)) {
			assert.equal(sha1(entries.get(name)), sha1(data), name);
		}
	});
}

test('a file that is not an archive is rejected instead of crashing', () => {
	assert.throws(() => readAll(join(dir, 'garbage.cbz')), /open failed|bad entry/);
});
