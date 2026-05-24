import type { LucideIcon } from "lucide-react";

export function EmptyState({
  icon: Icon,
  title,
  body,
}: {
  icon: LucideIcon;
  title: string;
  body: string;
}) {
  return (
    <div className="card flex flex-col items-center justify-center text-center px-8 py-16 max-w-xl mx-auto">
      <div className="flex h-12 w-12 items-center justify-center rounded-full border border-[var(--color-hairline-strong)] bg-[var(--color-surface-elevated)] mb-5">
        <Icon className="h-5 w-5 text-[var(--color-charcoal)]" />
      </div>
      <h3 className="font-display text-[26px] text-[var(--color-ink)] mb-2">
        {title}
      </h3>
      <p className="text-[14px] text-[var(--color-charcoal)] max-w-sm leading-[1.55]">
        {body}
      </p>
    </div>
  );
}
