{lib}: let
  inherit (lib.strings) fixedWidthString toLower;
  inherit (lib.trivial) toHexString;

  hexByte = value: fixedWidthString 2 "0" (toLower (toHexString value));

  initialPacketByte = "c3";
  quicVersion1 = "00000001";
  connectionIdBytes = 8;
  emptySourceIdAndToken = "0000";
  chromeInitialDatagramBytes = 1250;
  longHeaderBytes = 1 + 4 + 1 + connectionIdBytes + 1 + 1 + 2;
  protectedBytes = chromeInitialDatagramBytes - longHeaderBytes;
  twoByteVarintFlag = 16384;
  lengthField = toLower (toHexString (twoByteVarintFlag + protectedBytes));
  largestRandomTag = 1000;
in {
  S1 = 138;
  S2 = 26;
  H1 = 3458971180;
  H2 = 3184901570;
  H3 = 2021890721;
  H4 = 876255744;
  I1 = "<b 0x${initialPacketByte}${quicVersion1}${hexByte connectionIdBytes}><r ${toString connectionIdBytes}><b 0x${emptySourceIdAndToken}${lengthField}><r ${toString largestRandomTag}><r ${toString (protectedBytes - largestRandomTag)}>";
}
