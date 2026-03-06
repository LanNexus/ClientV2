/// Exit codes for command-line operations
class ExitCode {
  static const int success = 0;
  static const int unknownError = 1;
  static const int noCommandSpecified = 2;
  static const int unknownCommand = 3;
  static const int missingArguments = 4;
  static const int missingRequiredParameters = 5;
  static const int jsonParseError = 6;
  static const int registryUpdateFailed = 7;
  static const int notWindows = 8;
  static const int uacCancelled = 9;
  static const int fileCreateFailed = 10;
  static const int folderCreateFailed = 11;
  static const int fileRemoveFailed = 12;
  static const int folderRemoveFailed = 13;
  static const int findReplaceInFileFailed = 14;
}
