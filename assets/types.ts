// The props that `gizzard.gen.ts` types with a name. The server sends them in these shapes; streams, forms and
// uploads cannot be rendered yet.

/** A row of a `{:stream, _}` prop. `__dom_id` identifies it. */
export type StreamRow<Row> = Row & { readonly __dom_id: string };

/** A `{:async, _}` prop. The reason for a failure stays on the server. */
export type Async<Result> =
  | {
      readonly ok: true;
      readonly loading: boolean;
      readonly failed: boolean;
      readonly result: Result;
    }
  | {
      readonly ok: false;
      readonly loading: boolean;
      readonly failed: boolean;
      readonly result: null;
    };

/** A `{:page, _}` prop: an Ash offset or keyset page. */
export type Page<Row> = {
  readonly results: ReadonlyArray<Row>;
  readonly hasMore: boolean;
  readonly count: number | null;
  readonly limit: number | null;
} & (
  | { readonly offset: number | null }
  | { readonly before: string | null; readonly after: string | null }
);

export interface LiveFormField<Value> {
  readonly id: string;
  readonly name: string;
  readonly value: Value;
  readonly errors: ReadonlyArray<string>;
}

/** A `{:form, _}` prop. */
export interface LiveForm<Fields> {
  readonly id: string;
  readonly valid: boolean;
  readonly fields: { readonly [Name in keyof Fields]?: LiveFormField<Fields[Name]> };
  readonly lists: {
    readonly [Name in keyof Fields]?: {
      readonly name: string;
      readonly rows: ReadonlyArray<{ readonly id: string }>;
    };
  };
}

/** An `:upload` prop. */
export interface Upload {
  readonly ref: string;
  readonly name: string;
  readonly accept: string;
  readonly max_entries: number;
  readonly max_file_size: number;
  readonly entries: ReadonlyArray<{
    readonly ref: string;
    readonly client_name: string;
    readonly progress: number;
    readonly errors: ReadonlyArray<string>;
  }>;
  readonly errors: ReadonlyArray<string>;
}
