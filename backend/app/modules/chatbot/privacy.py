"""Keep chatbot URLs, headers and provider payloads out of application logs."""

from contextvars import ContextVar
import logging


chatbot_request = ContextVar("chatbot_request", default=False)


def _transport_log(record):
    # HTTP libraries can include URL filters, response bodies and auth headers.
    return not chatbot_request.get()


def _access_log(record):
    args = record.args
    if isinstance(args, tuple) and len(args) == 5 and "/chatbot/" in str(args[2]):
        _, method, _, protocol, status = args
        record.args = ("[redacted]", method, "/chatbot/[redacted]", protocol, status)
    return True


for name in ("httpx", "httpcore.connection", "httpcore.http11", "httpcore.http2",
             "httpcore.proxy", "google_genai.models", "google_genai._api_client",
             "google_genai.types", "google_genai.client", "google_genai._common"):
    logging.getLogger(name).addFilter(_transport_log)
logging.getLogger("uvicorn.access").addFilter(_access_log)
