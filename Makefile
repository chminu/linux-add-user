PREFIX=/usr/local
BINDIR=$(PREFIX)/bin

install:
	@echo "Installing add-user to $(BINDIR)..."
	@sudo install -m 755 add-user.sh $(BINDIR)/add-user
	@echo "Installation complete!"
	@echo "Usage: sudo add-user"

uninstall:
	@echo "Removing add-user from $(BINDIR)..."
	@sudo rm -f $(BINDIR)/add-user
	@echo "Uninstallation complete."