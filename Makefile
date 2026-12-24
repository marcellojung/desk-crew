.PHONY: app test characters run install
app:
	./scripts/build-app.sh
test:
	swift test
characters:
	swift run render-characters Resources/Characters
run: app
	open "build/Desk Crew.app"
install: app
	./scripts/install.sh
