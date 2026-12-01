
from fastapi import FastAPI
from fastapi.middleware.cors import CORSMiddleware
from app.modules.children.router import router as children_router
from app.modules.auth.router import router as auth_router

from app.config import settings

from app.modules.assessment.router import router as assessment_router
from app.modules.chatbot.service import router as chatbot_router
from app.modules.consent.router import router as consent_router
from app.modules.profile.router import router as profile_router
from app.modules.reports.router import router as reports_router

app = FastAPI(
    title=settings.APP_NAME,
    version="1.0.0",
    description="Backend API for Module 1: Developmental and Early Autism Risk Assessment System."
)

_cors_origins = [
    origin.strip()
    for origin in settings.CORS_ALLOW_ORIGINS.split(",")
    if origin.strip()
] or ["*"]

app.add_middleware(
    CORSMiddleware,
    allow_origins=_cors_origins,
    # Wildcard origins must not be combined with credentialed requests.
    # Authentication uses bearer tokens, not cookies.
    allow_credentials=_cors_origins != ["*"],
    allow_methods=["*"],
    allow_headers=["*"],
)

app.include_router(
    assessment_router,
    prefix=settings.API_PREFIX
)

app.include_router(
    reports_router,
    prefix=settings.API_PREFIX
)

app.include_router(
    consent_router,
    prefix=settings.API_PREFIX
)

app.include_router(
    profile_router,
    prefix=settings.API_PREFIX
)

app.include_router(
    auth_router,
    prefix=settings.API_PREFIX
)
app.include_router(
    children_router,
    prefix=settings.API_PREFIX
)
app.include_router(
    chatbot_router,
    prefix=settings.API_PREFIX
)
@app.get("/health", tags=["Health"])
async def health_check():
    return {
        "status": "ok",
        "service": settings.APP_NAME
    }


@app.get("/", tags=["Root"])
async def root():
    return {
        "message": "Early Childhood Assessment API is running",
        "docs": "/docs"
    }
