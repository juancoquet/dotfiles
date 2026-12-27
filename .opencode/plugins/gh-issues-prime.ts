import { execFile } from 'node:child_process';
import { Plugin } from '@opencode/plugin';

export default Plugin.define({
  id: 'gh-issues-prime',
  async setup(ctx) {
    const prime = await new Promise<string>((resolve) => {
      execFile(
        'sh',
        ['configs/agents/trackers/gh-issues/gh-issues-prime'],
        { cwd: ctx.location.directory },
        (error, stdout) => resolve(error ? '' : stdout),
      );
    });

    if (!prime) return;

    await ctx.session.hook('context', (event) => {
      event.system.push({ type: 'text', text: prime });
    });
    await ctx.session.hook('compaction', (event) => {
      event.system.push({ type: 'text', text: prime });
    });
  },
});
