package main

import (
"encoding/json"
"flag"
"fmt"
"os"

"github.com/aashiruu/kafka-shift-cloud/internal/integrity"
)

func main() {
pipeline := flag.String("pipeline", "a", "pipeline id (a, b, c)")
sourcePath := flag.String("source", "", "path to JSON array of source events")
sinkPath := flag.String("sink", "", "path to JSON array of sink events")
flag.Parse()

if *sourcePath == "" || *sinkPath == "" {
fmt.Fprintln(os.Stderr, "both -source and -sink are required")
os.Exit(2)
}

srcBytes, err := os.ReadFile(*sourcePath)
if err != nil {
fmt.Fprintf(os.Stderr, "read source: %v\n", err)
os.Exit(1)
}
sinkBytes, err := os.ReadFile(*sinkPath)
if err != nil {
fmt.Fprintf(os.Stderr, "read sink: %v\n", err)
os.Exit(1)
}

var src, sink []integrity.Event
if err := json.Unmarshal(srcBytes, &src); err != nil {
fmt.Fprintf(os.Stderr, "parse source: %v\n", err)
os.Exit(1)
}
if err := json.Unmarshal(sinkBytes, &sink); err != nil {
fmt.Fprintf(os.Stderr, "parse sink: %v\n", err)
os.Exit(1)
}

rep := integrity.Verify(*pipeline, src, sink)
out, _ := json.MarshalIndent(rep, "", "  ")
fmt.Println(string(out))
if !rep.Clean() {
os.Exit(1)
}
}
