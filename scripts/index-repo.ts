import { createHash } from "node:crypto";
import { mkdirSync, readFileSync, writeFileSync } from "node:fs";
import { dirname, relative, resolve } from "node:path";
import { fileURLToPath } from "node:url";
import { indexKnowledgeBase } from "../lib/indexer.ts";
import {
	createOpenAIClient,
	embedSkippingRejected,
	getDefaultEmbeddingModel,
	resolveApiKey,
} from "../lib/openai-client.ts";

const __filename = fileURLToPath(import.meta.url);
const __dirname = dirname(__filename);
const REPO_ROOT = resolve(__dirname, "..");
const DATA_DIR = resolve(REPO_ROOT, "data");
const INDEX_PATH = resolve(DATA_DIR, "index.json");

const EMBEDDING_BATCH_SIZE = 128;
const FREE_MODEL_REQUEST_INTERVAL_MS = 3100;
const EMBEDDING_MODEL = process.env.OPENAI_EMBEDDING_MODEL ?? getDefaultEmbeddingModel();

// The Dockerfile points this at a BuildKit cache mount, so the chunks the
// provider rejected in an earlier deploy are skipped without a request. Without
// the cache, every deploy splits the same rejected batches again, and at the
// free-model request rate that adds about an hour.
const REJECTED_CACHE_PATH = process.env.EMBEDDING_REJECTED_CACHE?.trim();

function wait(milliseconds: number): Promise<void> {
	return new Promise((resolve) => setTimeout(resolve, milliseconds));
}

// The model is part of the key: another model screens content differently.
function rejectionKey(text: string): string {
	return createHash("sha256").update(`${EMBEDDING_MODEL}\0${text}`).digest("hex");
}

function readRejectedKeys(): Set<string> {
	if (!REJECTED_CACHE_PATH) return new Set();
	try {
		return new Set(JSON.parse(readFileSync(REJECTED_CACHE_PATH, "utf-8")));
	} catch {
		// First build, or the cache was pruned: find the rejections again.
		return new Set();
	}
}

function writeRejectedKeys(keys: Set<string>): void {
	if (!REJECTED_CACHE_PATH) return;
	try {
		mkdirSync(dirname(REJECTED_CACHE_PATH), { recursive: true });
		writeFileSync(REJECTED_CACHE_PATH, JSON.stringify([...keys]), "utf-8");
	} catch (error) {
		console.warn(`Could not save the rejected-chunk cache: ${error}`);
	}
}

async function createEmbeddings(chunks: string[]): Promise<(number[] | null)[]> {
	const openai = createOpenAIClient();
	const embeddings: (number[] | null)[] = chunks.map(() => null);
	let requests = 0;

	const embed = async (batch: string[]): Promise<number[][]> => {
		// OpenRouter free models allow 20 requests per minute. Keep builds below
		// that limit, including the extra requests that split rejected batches,
		// while leaving paid OpenAI-compatible providers unthrottled.
		if (requests++ > 0 && EMBEDDING_MODEL.endsWith(":free")) {
			await wait(FREE_MODEL_REQUEST_INTERVAL_MS);
		}
		const response = await openai.embeddings.create({
			model: EMBEDDING_MODEL,
			input: batch,
			encoding_format: "float",
		});
		return [...response.data].sort((a, b) => (a.index ?? 0) - (b.index ?? 0)).map((item) => item.embedding);
	};

	const items = chunks.map((text, index) => ({ index, text, key: rejectionKey(text) }));
	const cachedRejections = readRejectedKeys();
	// Keep only the keys of current chunks, so the cache drops edited chunks.
	const rejected = new Set(items.filter((item) => cachedRejections.has(item.key)).map((item) => item.key));
	const pending = items.filter((item) => !rejected.has(item.key));
	console.log(`Skipping ${chunks.length - pending.length} chunks rejected in an earlier build`);

	try {
		for (let i = 0; i < pending.length; i += EMBEDDING_BATCH_SIZE) {
			const batch = pending.slice(i, i + EMBEDDING_BATCH_SIZE);
			const results = await embedSkippingRejected(
				batch.map((item) => item.text),
				embed,
			);
			batch.forEach((item, resultIndex) => {
				const embedding = results[resultIndex] ?? null;
				embeddings[item.index] = embedding;
				if (!embedding) rejected.add(item.key);
			});
		}
	} finally {
		// Save on failure too, so a rerun keeps the rejections found so far.
		writeRejectedKeys(rejected);
	}

	return embeddings;
}

async function main() {
	const apiKey = resolveApiKey();
	if (!apiKey) {
		console.error(
			"OPENAI_API_KEY (or OPENROUTER_API_KEY) is not set. Copy .env.example to .env and add your key.",
		);
		process.exit(1);
	}

	const chunks = await indexKnowledgeBase();
	if (chunks.length === 0) {
		console.error("No chunks found to index.");
		process.exit(1);
	}

	const texts = chunks.map((c) => c.text);
	const embeddings = await createEmbeddings(texts);

	const indexedChunks = chunks.flatMap((chunk, index) => {
		const embedding = embeddings[index];
		if (!embedding) {
			console.warn(`Skipped chunk the embedding provider rejected: ${chunk.path}`);
			return [];
		}
		return [{ path: chunk.path, text: chunk.text, metadata: chunk.metadata, embedding }];
	});
	if (indexedChunks.length === 0) {
		console.error("The embedding provider rejected every chunk.");
		process.exit(1);
	}

	mkdirSync(DATA_DIR, { recursive: true });
	writeFileSync(
		INDEX_PATH,
		JSON.stringify({
			schemaVersion: 2,
			generatedAt: new Date().toISOString(),
			model: EMBEDDING_MODEL,
			repository: process.env.GITHUB_REPOSITORY ?? "jellydn/my-ai-tools",
			sourceRef: process.env.GITHUB_SOURCE_REF?.trim() || "main",
			chunks: indexedChunks,
		}),
		"utf-8",
	);

	console.log(`Index saved to ${relative(REPO_ROOT, INDEX_PATH)}`);
	console.log(`Total chunks: ${indexedChunks.length}`);
}

main().catch((error) => {
	console.error(error);
	process.exit(1);
});
