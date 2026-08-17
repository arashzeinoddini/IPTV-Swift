# ZebraIPTV Documentation 📚

Welcome to the ZebraIPTV project documentation! This directory contains architectural guides, code examples, coding standards, and performance rules.

## 🚨 MANDATORY READING FOR ALL AGENTS

**Before writing ANY code, you MUST read:**
1. **[CODING_STANDARDS.md](./CODING_STANDARDS.md)** - Kotlin null safety & iOS performance overview
2. **[IOS_PERFORMANCE_RULES.md](./IOS_PERFORMANCE_RULES.md)** - MANDATORY for iOS development

**Violations will result in code review rejection.**

---

## 📋 Directory Structure

```
docs/
├── README.md                         # You are here! 👋
├── CODING_STANDARDS.md              # ⚠️ MANDATORY - Kotlin & iOS coding standards
├── IOS_PERFORMANCE_RULES.md         # ⚠️ MANDATORY - iOS performance rules
├── DETEKT_GUIDE.md                  # Detekt linting setup and usage
├── architecture/                     # Architectural patterns and decisions
│   ├── VIEWMODEL_ARCHITECTURE.md    # ViewModel architecture in KMP
│   └── VIEWMODEL_GUIDE.md           # Complete ViewModel comparison guide
├── examples/                         # Code examples and templates
│   └── AndroidViewModelWrapper_EXAMPLE.kt  # Android ViewModel wrapper template
├── localization/                     # Localization system docs
├── theme/                            # Theme system docs
├── player/                           # Video player docs
├── imagecache/                       # Image caching docs
└── updates/                          # Documentation updates and changelogs
    └── DOCUMENTATION_UPDATE.md       # File header & documentation improvements
```

## 📖 Quick Links

### 🔥 Critical Standards (READ FIRST)

**[CODING_STANDARDS.md](./CODING_STANDARDS.md)** - MANDATORY FOR ALL CODE
- ❌ No force unwrapping (`!!`) in Kotlin
- ❌ No force casting (`as`) - use `as?`
- ❌ Max 4 levels of nesting
- ✅ iOS main thread protection rules
- ✅ Performance targets and enforcement

**[IOS_PERFORMANCE_RULES.md](./IOS_PERFORMANCE_RULES.md)** - MANDATORY FOR iOS
- ❌ NO synchronous operations on main thread
- ✅ ALL images use `.backgroundDecode()`
- ✅ ALL list items use `.drawingGroup()`
- ✅ 60 FPS scroll performance required
- ✅ UIThreadMonitor enforcement

**[DETEKT_GUIDE.md](./DETEKT_GUIDE.md)** - Kotlin Linting
- Automated code quality enforcement
- How to run Detekt
- CI/CD integration

### Architecture Guides

**[ViewModel Architecture](architecture/VIEWMODEL_ARCHITECTURE.md)**
- Why we use plain Kotlin classes vs androidx.lifecycle.ViewModel
- Detailed pros & cons comparison
- The hybrid approach with platform wrappers
- Examples from industry leaders (Cash App, JetBrains, Touchlab)

**[ViewModel Guide](architecture/VIEWMODEL_GUIDE.md)**
- Complete comparison guide with real-world examples
- Decision matrix for choosing the right approach
- Side-by-side code comparisons
- Quick start guide for Android wrapper implementation

### Code Examples

**[Android ViewModel Wrapper](examples/AndroidViewModelWrapper_EXAMPLE.kt)**
- Ready-to-use Android ViewModel wrapper template
- Fully documented with detailed explanations
- Usage examples for Jetpack Compose and Fragments
- Dependency injection configuration

### Updates

**[Documentation Update](updates/DOCUMENTATION_UPDATE.md)**
- Summary of file header additions (22 Swift + 60+ Kotlin files)
- Enhanced documentation with humanized descriptions
- Before/after examples
- Build verification results

## 🎯 Philosophy

This documentation follows these principles:

1. **Human-First**: Written for developers, not machines. Uses analogies, metaphors, and clear explanations.
2. **Example-Driven**: Every concept has working code examples.
3. **Decision-Focused**: Explains not just *what* but *why* we made certain choices.
4. **Practical**: Provides actionable guidance and quick-start templates.
5. **Well-Organized**: Grouped by topic with clear navigation.

## 🤝 Contributing

When adding new documentation:

1. Place it in the appropriate directory:
   - `architecture/` - Design patterns, architectural decisions
   - `examples/` - Code templates, usage examples
   - `updates/` - Changelogs, update summaries

2. Follow the naming convention:
   - Use UPPERCASE for important guides: `VIEWMODEL_GUIDE.md`
   - Use descriptive names: `AndroidViewModelWrapper_EXAMPLE.kt`
   - Add topic prefixes: `FEATURE_ARCHITECTURE.md`

3. Include these sections:
   - Clear title and purpose
   - Table of contents (for longer docs)
   - Code examples with explanations
   - Best practices and anti-patterns
   - Links to related documentation

## 📚 Additional Resources

- **[AGENTS.md](../AGENTS.md)** - Project-wide guidelines and conventions
- **[README.md](../README.md)** - Project overview and setup
- **[VALIDATION_PROOF.md](../VALIDATION_PROOF.md)** - Validation and testing proof

---

*Last Updated: October 29, 2025*
