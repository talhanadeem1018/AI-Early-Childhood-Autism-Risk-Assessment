import 'package:flutter/material.dart';
import 'age_utils.dart';

class Validators {
  Validators._();
  static String? parentName(String? value) {
    final name = (value ?? '').trim();

    if (name.isEmpty) {
      return 'Please enter your full name.';
    }

    if (name.length < 2) {
      return 'Name must be at least 2 characters.';
    }

    if (name.length > 100) {
      return 'Name cannot exceed 100 characters.';
    }

    if (!RegExp(r'^[\p{L}\p{M} ]+$', unicode: true).hasMatch(name)) {
      return 'Name must contain only letters and spaces.';
    }

    return null;
  }

  static bool hasMinLength(String password) => password.length >= 8;

  static bool hasUppercase(String password) =>
      RegExp(r'[A-Z]').hasMatch(password);

  static bool hasLowercase(String password) =>
      RegExp(r'[a-z]').hasMatch(password);

  static bool hasNumber(String password) => RegExp(r'[0-9]').hasMatch(password);

  static bool hasSpecialCharacter(String password) =>
      RegExp(r'[!@#$%^&*(),.?":{}|<>_+=;~`/\[\]\\-]').hasMatch(password);

  static String? registrationPassword(String? value) {
    final password = value ?? '';

    if (password.isEmpty) {
      return 'Please enter a password.';
    }

    if (!hasMinLength(password) ||
        !hasUppercase(password) ||
        !hasLowercase(password) ||
        !hasNumber(password) ||
        !hasSpecialCharacter(password)) {
      return 'Please meet all password requirements.';
    }

    return null;
  }

  static String? email(String? value) {
    final trimmed = (value ?? '').trim();
    if (trimmed.isEmpty) return 'Please enter your email address.';
    final regex = RegExp(r'^[^@\s]+@[^@\s]+\.[^@\s]+$');
    if (!regex.hasMatch(trimmed)) return 'Please enter a valid email address.';
    return null;
  }

  static String? password(String? value) {
    final pwd = value ?? '';
    if (pwd.isEmpty) return 'Please enter a password.';
    if (pwd.length < 8) return 'Password must be at least 8 characters.';
    return null;
  }

  static String? childName(String? value) {
    final trimmed = (value ?? '').trim();
    if (trimmed.isEmpty) return 'Please enter the child’s name.';
    if (trimmed.length < 2) return 'Name must be at least 2 characters.';
    if (trimmed.length > 100) return 'Name must be 100 characters or fewer.';
    return null;
  }

  static String? childDob(DateTime? dob, {DateTime? now}) {
    if (dob == null) return 'Please select the child’s date of birth.';
    final today = DateUtils.dateOnly(now ?? DateTime.now());
    final cleanDob = DateUtils.dateOnly(dob);
    if (cleanDob.isAfter(today)) {
      return 'Date of birth cannot be in the future.';
    }
    final months = AgeUtils.calculateAgeInMonths(cleanDob, now: today);
    if (months < 0 || months > 60) {
      return 'NurtureSteps supports children aged 0 to 60 months (0-5 years) only.';
    }
    return null;
  }

  static String? screenTimeMinutes(String? value) {
    final raw = (value ?? '').trim();
    if (raw.isEmpty) return 'Enter duration in minutes.';
    final parsed = int.tryParse(raw);
    if (parsed == null) return 'Enter a whole number of minutes.';
    if (parsed < 0) return 'Duration cannot be negative.';
    if (parsed > 1440) {
      return 'Daily duration cannot exceed 1440 minutes (24 hours).';
    }
    return null;
  }

  static String? sessionCount(String? value) {
    final raw = (value ?? '').trim();
    final parsed = int.tryParse(raw);
    if (parsed == null || parsed < 1 || parsed > 200) {
      return 'Enter between 1 and 200 sessions.';
    }
    return null;
  }

  /// Optional phone number that accepts international formats.
  /// Empty is valid; when provided it must contain 7-15 digits and may start
  /// with a country code, e.g. +92 300 1234567 or (555) 010-9999.
  static String? optionalInternationalPhone(String? value) {
    final trimmed = (value ?? '').trim();
    if (trimmed.isEmpty) return null;
    if (!RegExp(r'^\+?[0-9(][0-9\s\-().]*$').hasMatch(trimmed)) {
      return 'Phone number may contain digits, spaces, dashes, parentheses and an optional leading +.';
    }
    final digits = trimmed.replaceAll(RegExp(r'\D'), '');
    if (digits.length < 7 || digits.length > 15) {
      return 'Phone number must contain between 7 and 15 digits.';
    }
    return null;
  }

  /// Only 11-digit contact numbers are acceptable (e.g. 03001234567).
  static String? contactNumber11Digits(String? value, {bool required = false}) {
    final trimmed = (value ?? '').trim();
    if (trimmed.isEmpty) {
      return required ? 'Please enter an 11-digit contact number.' : null;
    }
    final clean = trimmed.replaceAll(RegExp(r'[\s\-]'), '');
    if (!RegExp(r'^\d+$').hasMatch(clean)) {
      return 'Contact number must contain only numbers.';
    }
    if (clean.length != 11) {
      return 'Only 11-digit contact numbers are acceptable (e.g. 03001234567).';
    }
    return null;
  }

  /// Validates a Pakistani mobile number.
  /// Exactly 11 digits in the format 03XXXXXXXXX.
  /// Rejects letters, symbols, invalid lengths, and invalid prefixes.
  static String? pakistaniPhoneNumber(String? value, {bool isUrdu = false}) {
    if (value == null || value.trim().isEmpty) {
      return isUrdu
          ? 'برائے مہربانی موبائل نمبر درج کریں۔'
          : 'Please enter a mobile phone number.';
    }
    final clean = value.replaceAll(RegExp(r'[\s\-]'), '');
    if (!RegExp(r'^\d+$').hasMatch(clean)) {
      return isUrdu
          ? 'موبائل نمبر میں صرف ہندسے ہو سکتے ہیں۔'
          : 'Phone number must contain only digits.';
    }
    if (clean.length != 11) {
      return isUrdu
          ? 'پاکستانی موبائل نمبر ۱۱ ہندسوں پر مشتمل ہونا چاہیے (03XXXXXXXXX)۔'
          : 'Pakistani phone number must be exactly 11 digits (03XXXXXXXXX).';
    }
    if (!clean.startsWith('03')) {
      return isUrdu
          ? 'نمبر 03 سے شروع ہونا چاہیے (مثال: 03001234567)۔'
          : 'Phone number must start with 03 (e.g. 03001234567).';
    }
    return null;
  }
}
