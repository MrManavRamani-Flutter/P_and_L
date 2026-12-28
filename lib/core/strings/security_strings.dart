/// Strings for App Lock, Login, Forgot PIN, and Security Settings.
class SecurityStrings {
  SecurityStrings._();

  static const String settingsTitle = 'Settings & Security';
  static const String settingsSubtitle =
      'Manage App Lock (ON/OFF), Reset PIN, and Forgot PIN recovery';

  static const String loginTitle = 'App Lock — Login';
  static const String forgotTitle = 'Forgot PIN / Recovery';
  static const String lockOn = 'Lock ON';
  static const String lockOff = 'Lock OFF';
  static const String lockNow = 'Lock Now';

  static const String enableStartupLock = 'Enable Startup PIN Lock';
  static const String enterPin = 'Enter PIN / Passcode';
  static const String pinMinLengthHint = 'Minimum 4 digits/chars';
  static const String unlockSoftware = 'Unlock Software';
  static const String forgotPin = 'Forgot PIN?';
  static const String backToLogin = 'Back to Login';

  static const String securityQuestion = 'Security Question';
  static const String defaultQuestion = 'What is your factory city name?';
  static const String securityAnswer = 'Security Answer';
  static const String verifyAnswer = 'Verify Answer';
  static const String saveNewPinUnlock = 'Save New PIN & Unlock';
  static const String changePin = 'Change PIN';
  static const String resetLock = 'Reset Lock';

  static const String pinRequired = 'Please enter your PIN.';
  static const String pinIncorrect = 'Incorrect PIN. Please try again.';
  static const String pinUpdated = 'PIN updated successfully!';
  static const String currentPinIncorrect = 'Current PIN is incorrect.';
  static const String answerMismatch = 'Security answer did not match.';
  static const String lockEnabledMsg =
      'App Lock enabled! Next app launch will ask for PIN.';
  static const String lockResetMsg = 'App Lock has been reset.';
}

