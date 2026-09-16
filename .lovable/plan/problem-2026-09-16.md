## Problem
When a user searches for a PO and clicks the "select all" checkbox, the previously selected rows (from other searches) are lost. The checkbox currently **replaces** the whole selection with only the rows matching the current search.

## Cause
`handleToggleAll` in `src/pages/Index.tsx` builds a brand-new selection containing only the filtered rows — everything selected earlier is discarded.

## Fix
Single change in `src/pages/Index.tsx` — make select-all **merge** instead of replace:

- **Not all visible rows selected** → add the filtered rows to the existing selection (keep everything already selected).
- **All visible rows already selected** → uncheck only the filtered rows; rows selected from earlier searches stay selected.

```ts
const handleToggleAll = () => {
  setSelectedKeys((prev) => {
    const next = new Set(prev);
    if (allSelected) {
      filteredRows.forEach((r) => next.delete(rowKey(r)));
    } else {
      filteredRows.forEach((r) => next.add(rowKey(r)));
    }
    return next;
  });
};
```

## Deploy after build
Frontend-only change. On the production server: `git pull`, `npm run build`, restart the frontend on port 8082, hard refresh (Ctrl+F5).

## Out of scope
No table, proxy, or SQL changes.
