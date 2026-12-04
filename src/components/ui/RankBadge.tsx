import Image from 'next/image';
import type { CSSProperties } from 'react';
import { getMetalTier } from '@/utils/levels';
import { BADGE_ART, type BadgeStamp } from '@/utils/badgeArt';

interface RankBadgeProps {
  level: number;
  /** Width and height in pixels. */
  size?: number;
}

function rgba(hex: string, alpha: number): string {
  const v = parseInt(hex.slice(1), 16);
  return `rgba(${(v >> 16) & 255}, ${(v >> 8) & 255}, ${v & 255}, ${alpha})`;
}

function Stamp({ text, stamp, size }: { text: string; stamp: BadgeStamp; size: number }) {
  const style: CSSProperties = {
    left: stamp.x * size,
    top: stamp.y * size,
    fontSize: stamp.size * size,
    color: rgba(stamp.fill, stamp.opacity),
    textShadow: stamp.shadowOpacity
      ? `0 ${stamp.shadowOffset * size}px 0 ${rgba(stamp.shadow, stamp.shadowOpacity)}`
      : undefined,
    // Lettering on a face seen at an angle is sheared to sit on it.
    transform: `translate(-50%, -50%) matrix(1, ${stamp.skew}, 0, 1, 0, 0)`,
  };
  return (
    <span aria-hidden className="absolute whitespace-nowrap font-display font-extrabold leading-none tabular" style={style}>
      {text}
    </span>
  );
}

/**
 * A rank's badge: the metal drawn as what it is or is made into, with its
 * symbol and the level set over it. The artwork and where the lettering sits
 * come from tools/badges, the same designs the iOS app draws.
 */
export default function RankBadge({ level, size = 48 }: RankBadgeProps) {
  const tier = getMetalTier(level);
  const art = BADGE_ART[tier.key];
  return (
    <span
      role="img"
      aria-label={`Level ${level}, ${tier.name}`}
      className="relative inline-block shrink-0"
      style={{ width: size, height: size }}
    >
      <Image src={`/badges/${tier.key}.svg`} alt="" width={size} height={size} unoptimized className="absolute inset-0 h-full w-full" />
      {art && (
        <>
          <Stamp text={art.symbol} stamp={art.symbolStamp} size={size} />
          <Stamp text={String(level)} stamp={art.numberStamp} size={size} />
        </>
      )}
    </span>
  );
}
