# Phase 4 notes

Phase 4 gave an island the two kinds of content that LiveView keeps owning: a LiveView stream as a list prop,
mirrored from a real stream container, and HEEx slots rendered inside the island through `<.portal>`.

## Cost of a stream

Measured once, on an Apple M4 Max, with Chromium 161, the production bundle and LiveView 1.2.18. Rows have an
`id` and about 60 characters of text. Each figure is compared with a native stream of the same rows on the same
page of the test application.

| | 1,000 rows | 10,000 rows | Method |
|---|---|---|---|
| Dead render, native stream | 86 KiB (6.8 gzip) | 850 KiB (56 gzip) | Bytes of the whole HTTP response; gzip by Node's `gzipSync` |
| Dead render, island without server rendering | 155 KiB (10 gzip) | 1,553 KiB (87 gzip) | Same |
| Dead render, island server-rendered | 307 KiB (20 gzip) | 3,093 KiB (173 gzip) | Same, through the test SSR plug |
| Island's first read of the container | 0.9 ms (0.8 to 1.0) | 7.7 ms (7.6 to 8.3) | `performance.now()` around the read, in a build made for this; median of 7 loads |
| Read after one insert | 0.1 ms (0.1 to 0.2) | 1.1 ms (1.0 to 1.3) | Same, over every read after an insert |
| One insert, native stream | 0.5 ms (0.3 to 1.4) | 2.9 ms (2.6 to 5.2) | From the socket's `diff` message to the return of its handler; 7 loads of 5 inserts at index 0, native and island loads alternating; median |
| One insert, island | 1.7 ms (1.3 to 3.6) | 13.1 ms (11.1 to 17.9) | Same. It covers LiveView's patch, the read, `reconcile` and Solid's DOM update, and not layout or paint |

The island's time grows with the rows and not with the change: the read, the keyed `reconcile` and `<For>` each
walk the whole list. No number is unusable, so nothing was optimised. The docs advise: keep a stream that feeds
an island to a few thousand rows.
