"""Chatbot module for NurtureSteps.

Provides child-aware conversational UI backed by deterministic summaries,
persistent RLS-scoped history and a provider interface that falls back to a
mock or deterministic responder when the live AI service is not configured.
"""

__all__ = [
    "router",
    "service",
    "repository",
    "context",
    "schemas",
    "providers",
    "deterministic_summary",
]
