export const rexSession = ({ threadId }) => ({
  link: `rex://session/session:${threadId}`,
  isNew: true,
});

export const withRex = (summary) => ({
  ...summary,
  plugins: [...summary.plugins, { id: "rex", name: "Rex", status: "running" }],
});
