export const FORMATTER_RATE_LIMIT = 5;
export const FORMATTER_RATE_WINDOW_MS = 60_000;

export interface RateLimitState {
  windowStartedAtMs: number;
  requestCount: number;
}

export interface RateLimitDecision {
  allowed: boolean;
  nextState: RateLimitState;
  retryAfterMs: number;
}

export function decideRateLimit(
  state: RateLimitState | undefined,
  nowMs: number,
): RateLimitDecision {
  const expired = !state || nowMs - state.windowStartedAtMs >= FORMATTER_RATE_WINDOW_MS || nowMs < state.windowStartedAtMs;
  if (expired) {
    return {
      allowed: true,
      nextState: { windowStartedAtMs: nowMs, requestCount: 1 },
      retryAfterMs: 0,
    };
  }
  if (state.requestCount >= FORMATTER_RATE_LIMIT) {
    return {
      allowed: false,
      nextState: state,
      retryAfterMs: Math.max(1, state.windowStartedAtMs + FORMATTER_RATE_WINDOW_MS - nowMs),
    };
  }
  return {
    allowed: true,
    nextState: { ...state, requestCount: state.requestCount + 1 },
    retryAfterMs: 0,
  };
}
