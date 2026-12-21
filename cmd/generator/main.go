package main

import (
"flag"
"fmt"
"os"
"time"
)

func main() {
pipeline := flag.String("pipeline", "a", "pipeline id (a, b, c)")
rate := flag.Int("rate", 10, "events per second")
count := flag.Int("count", 20, "total synthetic events to emit")
dryRun := flag.Bool("dry-run", true, "print synthetic rows without Postgres connection")
flag.Parse()

if *rate <= 0 || *count <= 0 {
fmt.Fprintln(os.Stderr, "rate and count must be positive")
os.Exit(2)
}

interval := time.Second / time.Duration(*rate)
for i := 1; i <= *count; i++ {
key := fmt.Sprintf("acct-%02d", (i%5)+1)
if *dryRun {
fmt.Printf("pipeline=%s key=%s seq=%d\n", *pipeline, key, i)
}
if i < *count && *dryRun {
time.Sleep(interval / 10)
}
}
}
