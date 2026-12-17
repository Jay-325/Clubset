import { beforeEach, describe, expect, it, vi } from "vitest";
import { renderHook, waitFor } from "@testing-library/react";
import { QueryClient, QueryClientProvider } from "@tanstack/react-query";
import React from "react";

/**
 * PostgREST embeds the related profile under the plural table name
 * ("profiles"). The pages read "profile" (singular), so both hooks have to
 * map the key. These tests pin that mapping.
 */

const rows = [
  {
    id: "membership-1",
    user_id: "user-1",
    club_id: "club-1",
    status: "active",
    joined_at: "2026-01-01T00:00:00Z",
    profiles: { id: "user-1", full_name: "Ada Lovelace", grade: 11, avatar_url: null },
  },
];

/** A thenable, chainable query builder: `.eq()` returns itself, awaiting it
 * resolves the result. */
function chain(result: { data: unknown[]; error: null }) {
  const self: {
    eq: ReturnType<typeof vi.fn>;
    order: ReturnType<typeof vi.fn>;
    then: (
      resolve: (value: { data: unknown[]; error: null }) => unknown,
      reject?: (reason: unknown) => unknown,
    ) => Promise<unknown>;
  } = {
    eq: vi.fn(() => self),
    order: vi.fn(() => self),
    then: (resolve, reject) => Promise.resolve(result).then(resolve, reject),
  };
  return self;
}

const mockSelect = vi.fn(() => chain({ data: rows, error: null }));
const mockFrom = vi.fn(() => ({ select: mockSelect }));

vi.mock("@/lib/supabase/client", () => ({
  getSupabaseClient: vi.fn(() => ({ from: mockFrom })),
}));

import { useClubMembers, useJoinRequests } from "./queries";

function makeWrapper(queryClient: QueryClient) {
  return ({ children }: { children: React.ReactNode }) =>
    React.createElement(QueryClientProvider, { client: queryClient }, children);
}

beforeEach(() => {
  vi.clearAllMocks();
  mockSelect.mockImplementation(() => chain({ data: rows, error: null }));
});

describe("useClubMembers", () => {
  it("exposes the embedded profile under the singular key the pages read", async () => {
    const queryClient = new QueryClient({
      defaultOptions: { queries: { retry: false, gcTime: 0 } },
    });

    const { result } = renderHook(() => useClubMembers("club-1"), {
      wrapper: makeWrapper(queryClient),
    });

    await waitFor(() => expect(result.current.isLoading).toBe(false));

    expect(result.current.data?.[0]?.profile?.full_name).toBe("Ada Lovelace");
    expect(result.current.data?.[0]?.profile?.grade).toBe(11);
  });

  it("keeps the membership row itself intact", async () => {
    const queryClient = new QueryClient({
      defaultOptions: { queries: { retry: false, gcTime: 0 } },
    });

    const { result } = renderHook(() => useClubMembers("club-1"), {
      wrapper: makeWrapper(queryClient),
    });

    await waitFor(() => expect(result.current.isLoading).toBe(false));

    expect(result.current.data?.[0]?.user_id).toBe("user-1");
    expect(result.current.data?.[0]?.status).toBe("active");
  });
});

describe("useJoinRequests", () => {
  it("exposes the embedded profile under the singular key the pages read", async () => {
    const queryClient = new QueryClient({
      defaultOptions: { queries: { retry: false, gcTime: 0 } },
    });

    const { result } = renderHook(() => useJoinRequests("club-1"), {
      wrapper: makeWrapper(queryClient),
    });

    await waitFor(() => expect(result.current.isLoading).toBe(false));

    expect(result.current.data?.[0]?.profile?.full_name).toBe("Ada Lovelace");
  });
});
