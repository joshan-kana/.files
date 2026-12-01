const entities = require('@jetbrains/youtrack-scripting-api/entities');
const http = require('@jetbrains/youtrack-scripting-api/http');

exports.rule = entities.Issue.onChange({
  title: 'Synchronize technical review titles',
  guard: (ctx) => ctx.issue.isReported && ctx.issue.isChanged('summary'),
  action: (ctx) => {
    ctx.store('previousSummary', ctx.issue.oldValue('summary') || '');
    ctx.invokeAsync('syncTitles', 0, ctx.issue.idReadable);
  },
  asyncFunctions: {
    syncTitles: (ctx) => {
      const issue = ctx.issue;
    const connection = new http.Connection('https://api.github.com');
    connection.bearerAuth(ctx.settings.githubToken);
    connection.addHeader('Accept', 'application/vnd.github+json');
    connection.addHeader('Content-Type', 'application/json');

    const prefix = issue.idReadable + ': ';
    const previousSummary = (ctx.load('previousSummary') || '').replace(/\s+/g, ' ').trim();
    const previousTitle = prefix + previousSummary;
    const query = 'repo:joshan-kana/.files is:pr is:open ' + issue.idReadable;
    const response = connection.getSync('/search/issues', [
      { name: 'q', value: query },
      { name: 'per_page', value: '100' },
    ]);
    if (!response || response.code !== 200) {
      console.warn('Unable to find code reviews linked to ' + issue.idReadable);
      return;
    }

    const summary = issue.summary.replace(/\s+/g, ' ').trim();
    const workItem = 'https://infrastructure.youtrack.cloud/issue/' + issue.idReadable;
    const results = JSON.parse(response.response).items || [];
    results.forEach((review) => {
      if (!review.pull_request ||
          (review.body || '').trim() !== workItem ||
          !review.title.startsWith(prefix)) {
        return;
      }
      const suffix = previousSummary && review.title.startsWith(previousTitle)
        ? review.title.slice(previousTitle.length) : '';
      const title = (prefix + summary + suffix).slice(0, 256);
      if (review.title === title) {
        return;
      }
      const updated = connection.patchSync(
        '/repos/joshan-kana/.files/pulls/' + review.number,
        [],
        JSON.stringify({ title: title })
      );
      if (!updated || updated.code !== 200) {
        console.warn('Unable to update PR #' + review.number);
      }
    });
    },
  },
});
