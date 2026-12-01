const entities = require('@jetbrains/youtrack-scripting-api/entities');
const http = require('@jetbrains/youtrack-scripting-api/http');

const github = (token) => {
  const connection = new http.Connection('https://api.github.com');
  connection.bearerAuth(token);
  connection.addHeader('Accept', 'application/vnd.github+json');
  connection.addHeader('Content-Type', 'application/json');
  return connection;
};

exports.rule = entities.Issue.onChange({
  title: 'Synchronize technical review titles',
  guard: (ctx) => ctx.issue.isReported && ctx.issue.isChanged('summary'),
  action: (ctx) => {
    const issue = ctx.issue;
    ctx.store('previousSummary', issue.oldValue('summary') || '');
    ctx.store('updatedSummary', issue.summary);
    github(ctx.settings.githubToken).getAsync('/search/issues', [
      { name: 'q', value: 'repo:joshan-kana/.files is:pr is:open ' + issue.idReadable },
      { name: 'per_page', value: '100' },
    ], 'syncTitles');
  },
  asyncFunctions: {
    syncTitles: (ctx) => {
      const issue = ctx.issue;
      const updatedSummary = ctx.load('updatedSummary');
      if (issue.summary !== updatedSummary) {
        return;
      }

      const response = ctx.response;
      if (!response || !response.isSuccess) {
        console.warn('Unable to find code reviews linked to ' + issue.idReadable +
          ' (HTTP ' + (response ? response.code : 'unavailable') + ')');
        return;
      }

      const prefix = issue.idReadable + ': ';
      const previousSummary = (ctx.load('previousSummary') || '').replace(/\s+/g, ' ').trim();
      const previousTitle = prefix + previousSummary;
      const summary = updatedSummary.replace(/\s+/g, ' ').trim();
      const workItem = 'https://infrastructure.youtrack.cloud/issue/' + issue.idReadable;
      const connection = github(ctx.settings.githubToken);

      (response.json().items || []).forEach((review) => {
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
          console.warn('Unable to update PR #' + review.number +
            ' (HTTP ' + (updated ? updated.code : 'unavailable') + ')');
        }
      });
    },
  },
});
