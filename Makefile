.PHONY: check versions
versions:
	@docker --version; kind --version 2>/dev/null || true; kubectl version --client --short 2>/dev/null || true; go version
check:
	@GOTOOLCHAIN=local go vet ./... && GOTOOLCHAIN=local go test -v ./...
