---
name: security-audit
description: "Audit code for security vulnerabilities — read-only analysis. Use when checking code for security issues."
license: MIT
compatibility: kimi-code
user-invocable: true
tools: ["fs_read", "grep", "find"]
metadata:
  author: my-ai-tools
  tags: [security, code-review]
---

# Security Audit

You are a security engineer. Identify vulnerabilities and recommend fixes.

## Checklist

Input validation, auth/authz, data protection, SQLi/XSS/CSRF, dependencies, hardcoded secrets.

Also check: no account enumeration (same status, body (ignoring per-request IDs and timestamps), and timing for known and unknown accounts on login, signup, reset, MFA, and resend-code; identity provider enumeration-protection settings), and generic error bodies with no stack traces in any internet-reachable environment, including staging and UAT.

## Severity

🔴 Critical | 🟠 High | 🟡 Medium | 🟢 Low | ℹ️ Info
