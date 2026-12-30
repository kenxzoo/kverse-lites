"use client";

export default function Error({ error, reset }: { error: Error; reset: () => void }) {
  return (
    <div className="mx-auto max-w-md space-y-3 rounded-2xl border border-fg/10 p-6 text-center">
      <p className="font-semibold">Something went wrong on this page.</p>
      <p data-noi18n className="break-words text-xs text-muted">{error.message}</p>
      <div className="flex justify-center gap-4 text-sm">
        <button onClick={reset} className="underline">Try again</button>
        <button onClick={() => location.reload()} className="underline">Reload</button>
      </div>
    </div>
  );
}
