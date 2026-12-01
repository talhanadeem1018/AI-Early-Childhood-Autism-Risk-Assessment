"""Typed errors for the assessment report module."""


class ReportError(Exception):
    """Base class for report failures with a safe, user-facing message."""


class ReportNotFoundError(ReportError):
    """The assessment or report does not exist or is not owned by the caller."""


class ReportNotReadyError(ReportError):
    """A stored report exists but is not in a downloadable state."""


class ReportConflictError(ReportError):
    """Another report generation won a concurrent race."""


class ReportFileMissingError(ReportError):
    """Report metadata exists but the Storage object cannot be found."""


class ReportStorageError(ReportError):
    """Storage or its backend could not complete the request."""


class ReportStorageNotConfiguredError(ReportStorageError):
    """The server-side Storage credential is not configured."""


class ReportGenerationError(ReportError):
    """The PDF or its metadata could not be produced completely."""
