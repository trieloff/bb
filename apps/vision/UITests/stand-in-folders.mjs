const HOME = "/home/dev";
const folders = {
  "/": ["home"],
  "/home": ["dev"],
  [HOME]: ["demo-app", "notes", "storefront"],
  [`${HOME}/demo-app`]: ["docs", "src"],
};
const files = { [`${HOME}/demo-app`]: ["package.json"] };

const under = (parent, name) =>
  parent === "/" ? `/${name}` : `${parent}/${name}`;

export function folder(directory) {
  const path = directory ?? HOME;
  const listed = (kind, names = []) =>
    names.map((name) => ({ kind, name, path: under(path, name) }));
  return {
    directory: path,
    parent: path === "/" ? null : path.slice(0, path.lastIndexOf("/")) || "/",
    entries: [
      ...listed("directory", folders[path]),
      ...listed("file", files[path]),
    ],
    roots: ["/"],
  };
}
