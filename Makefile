.PHONY: test app install bench clean
test:
	swift test
app:
	./scripts/build-app.sh
install:
	./scripts/install.sh
bench: app
	build/pmprobe bench "$(CURDIR)/build/Pointsman.app" "$(CURDIR)/build/Sink.app" 30
clean:
	rm -rf .build build
