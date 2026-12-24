const archived = new Set();

export const ARCHIVED = ["archived-changed"];

export const restoreArchive = () => archived.clear();

export function setArchived(id, isArchived) {
  if (isArchived) archived.add(id);
  else archived.delete(id);
}

export function withArchived(value) {
  if (Array.isArray(value)) return value.map(withArchived);
  if (value === null || typeof value !== "object") return value;
  const entries = Object.entries(value).map(([key, inner]) => [
    key,
    key === "archivedAt" && archived.has(value.id)
      ? value.createdAt
      : withArchived(inner),
  ]);
  return Object.fromEntries(entries);
}
