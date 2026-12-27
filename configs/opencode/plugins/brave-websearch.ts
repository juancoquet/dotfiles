import { readFile } from 'node:fs/promises';
import { homedir } from 'node:os';
import { join } from 'node:path';
import { Plugin } from '@opencode/plugin';

interface BraveResult {
  title?: string;
  url: string;
  description?: string;
  page_age?: string;
}

interface BraveResponse {
  web?: {
    results?: BraveResult[];
  };
}

interface SearchResult {
  url: string;
  title: string;
  content: string;
  time: { published?: number };
}

function readSecret(text: string, key: string): string | undefined {
  const match = text.match(new RegExp(`^${key}=(.*)$`, 'm'));
  return match?.[1]?.trim().replace(/^['"]|['"]$/g, '');
}

async function loadApiKey(): Promise<string | undefined> {
  if (process.env.BRAVE_API_KEY) return process.env.BRAVE_API_KEY;

  const path =
    process.env.DOTFILES_SECRETS_FILE ??
    join(homedir(), '.config/dotfiles/secrets.env');
  try {
    return readSecret(await readFile(path, 'utf8'), 'BRAVE_API_KEY');
  } catch {
    return undefined;
  }
}

function cleanText(value: string): string {
  return value.replace(/<[^>]*>/g, '').replace(/\s+/g, ' ').trim();
}

export default Plugin.define({
  id: 'brave-websearch',
  async setup(ctx) {
    const apiKey = await loadApiKey();
    if (!apiKey) {
      console.warn('brave-websearch: BRAVE_API_KEY is not set');
      return;
    }

    await ctx.websearch.transform((editor) => {
      editor.add({
        id: 'brave',
        name: 'Brave Search',
        async execute({ query }, { signal }) {
          const url = new URL('https://api.search.brave.com/res/v1/web/search');
          url.searchParams.set('q', query);
          url.searchParams.set('count', '8');

          const response = await fetch(url, {
            signal,
            headers: {
              Accept: 'application/json',
              'X-Subscription-Token': apiKey,
            },
          });
          if (!response.ok) {
            throw new Error(`Brave Search request failed with status ${response.status}`);
          }

          const data = (await response.json()) as BraveResponse;
          return (data.web?.results ?? []).map((result): SearchResult => {
            const published = result.page_age ? Date.parse(result.page_age) : Number.NaN;
            return {
              url: result.url,
              title: result.title ?? result.url,
              content: cleanText(result.description ?? ''),
              time: Number.isNaN(published) ? {} : { published },
            };
          });
        },
      });
      editor.default.set('brave');
    });
  },
});
