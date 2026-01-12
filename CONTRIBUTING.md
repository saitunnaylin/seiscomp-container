# Contributing to SeisComP Container

Thanks for wanting to contribute! 🎉 We're happy to have you here. This guide will help you get started - don't worry, it's simpler than it looks!

## Getting Started

Here's the basic workflow (we'll explain each step):

1. **Fork the repository**: [https://github.com/saitunnaylin/seiscomp-container](https://github.com/saitunnaylin/seiscomp-container)
   - Click the "Fork" button on GitHub
2. **Clone your fork**: `git clone git@github.com:YOUR_USERNAME/seiscomp-container.git`
3. **Create a branch**: `git checkout -b feature/your-feature-name`
   - Use a descriptive name like `feature/add-logging` or `fix/database-connection`
4. **Make your changes** - go wild! 🚀
5. **Test your changes** - make sure things still work
6. **Submit a pull request** - we'll review it together

## Development Setup

```bash
# Clone repository
git clone git@github.com:saitunnaylin/seiscomp-container.git
cd seiscomp-container

# Build base image
./build.sh

# Start development environment
docker-compose up -d

# Make changes and test
# ...

# Rebuild after changes
docker-compose build
docker-compose up -d
```

## Code Style

### Shell Scripts

- Use `#!/usr/bin/env bash` shebang
- Follow [Google Shell Style Guide](https://google.github.io/styleguide/shellguide.html)
- Use `set -euo pipefail` for error handling
- Comment complex logic

### Dockerfiles

- Use multi-stage builds when appropriate
- Minimize layers
- Use specific version tags
- Clean up apt cache in same RUN command

### YAML Files

- Use 2-space indentation
- Quote strings with special characters
- Group related settings

## Testing

Before submitting:

1. **Build test**: Verify all images build successfully
   ```bash
   docker-compose build
   ```

2. **Startup test**: Ensure all services start
   ```bash
   docker-compose up -d
   docker-compose ps
   ```

3. **Functionality test**: Verify core functionality works
   - Database connection
   - scmaster messaging
   - GUI access

## Pull Request Process

1. Update CHANGELOG.md with your changes
2. Ensure all tests pass
3. Update documentation if needed
4. Submit PR with clear description
5. Respond to review feedback

## Commit Messages

Follow [Conventional Commits](https://www.conventionalcommits.org/):

```
feat: add new feature
fix: fix bug
docs: update documentation
refactor: code refactoring
test: add tests
chore: maintenance tasks
```

## Questions?

Open an issue for:
- Bug reports
- Feature requests
- Questions about implementation
- Documentation improvements

---

Thank you for contributing! 🎉
