# Gowin 27 MHz timing

| Build | Reported Fmax | Setup violating endpoints | Hold violating endpoints |
| --- | ---: | ---: | ---: |
| A | 88.075 MHz | 0 | 0 |
| B | 49.370 MHz | 0 | 0 |
| C | 27.394 MHz | 0 | 0 |

The external clock is constrained to 37.037 ns. Asynchronous UART and button
inputs are excluded from synchronous input path timing. Build C closes the
27 MHz constraint with limited frequency margin. Check the report again
after future RTL or constraint changes. See `impl/pnr/build_*.tr.html`.
