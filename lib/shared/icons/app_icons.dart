/// The only place that names Lucide glyphs (design: docs/redesign/17 and 18).
///
/// Names say what the icon means; pick by meaning, not by look. `*Selected`
/// variants (stroke 3) are for the active bottom-navigation tab only.
library;

import 'package:flutter/widgets.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';
import 'package:lucide_icons_flutter/lucide_icons_600.dart';

abstract final class AppIconSize {
  static const double small = 16;
  static const double medium = 20;
  static const double normal = 24;
  static const double large = 28;
  static const double emptyState = 40;
}

abstract final class AppIcons {
  // Navigation
  static const IconData home = LucideIcons.house;
  static const IconData homeSelected = LucideIcons600.house;
  static const IconData orders = LucideIcons.clipboardList;
  static const IconData ordersSelected = LucideIcons600.clipboardList;
  static const IconData drafts = LucideIcons.cloudUpload;
  static const IconData draftsSelected = LucideIcons600.cloudUpload;
  static const IconData account = LucideIcons.userRound;
  static const IconData accountSelected = LucideIcons600.userRound;
  static const IconData stocktake = LucideIcons.clipboardCheck;
  static const IconData stocktakeSelected = LucideIcons600.clipboardCheck;
  static const IconData scanSelected = LucideIcons600.scanQrCode;
  static const IconData back = LucideIcons.arrowLeft;
  static const IconData previous = LucideIcons.chevronLeft;
  static const IconData expand = LucideIcons.chevronDown;
  static const IconData next = LucideIcons.chevronRight;
  static const IconData apps = LucideIcons.layoutGrid;
  static const IconData logout = LucideIcons.logOut;
  static const IconData openExternal = LucideIcons.externalLink;

  // Scanning and labels
  static const IconData scan = LucideIcons.scanQrCode;
  static const IconData qrCode = LucideIcons.qrCode;
  static const IconData flash = LucideIcons.zap;

  // Feedback
  static const IconData success = LucideIcons.circleCheck;
  static const IconData check = LucideIcons.check;
  static const IconData error = LucideIcons.circleAlert;
  static const IconData warning = LucideIcons.triangleAlert;
  static const IconData info = LucideIcons.info;
  static const IconData cancel = LucideIcons.circleX;
  static const IconData blocked = LucideIcons.ban;
  static const IconData pending = LucideIcons.hourglass;
  static const IconData verified = LucideIcons.badgeCheck;
  static const IconData offline = LucideIcons.cloudOff;
  static const IconData noLocalData = LucideIcons.cloudDownload;
  static const IconData empty = LucideIcons.inbox;
  static const IconData radioOn = LucideIcons.circleDot;
  static const IconData radioOff = LucideIcons.circle;

  // Actions
  static const IconData add = LucideIcons.plus;
  static const IconData remove = LucideIcons.minus;
  static const IconData removeItem = LucideIcons.circleMinus;
  static const IconData edit = LucideIcons.pencil;
  static const IconData editDraft = LucideIcons.filePenLine;
  static const IconData delete = LucideIcons.trash2;
  static const IconData close = LucideIcons.x;
  static const IconData search = LucideIcons.search;
  static const IconData refresh = LucideIcons.refreshCw;
  static const IconData syncCatalog = LucideIcons.refreshCcw;
  static const IconData send = LucideIcons.send;
  static const IconData sort = LucideIcons.arrowDownWideNarrow;
  static const IconData filter = LucideIcons.slidersHorizontal;
  static const IconData clearFilter = LucideIcons.funnelX;
  static const IconData restore = LucideIcons.rotateCcw;
  static const IconData download = LucideIcons.download;
  static const IconData print = LucideIcons.printer;
  static const IconData split = LucideIcons.split;
  static const IconData show = LucideIcons.eye;
  static const IconData hide = LucideIcons.eyeOff;

  // Objects
  static const IconData product = LucideIcons.package;
  static const IconData category = LucideIcons.folderTree;
  static const IconData store = LucideIcons.store;
  static const IconData addStore = LucideIcons.store;
  static const IconData addRetailer = LucideIcons.userRoundPlus;
  static const IconData location = LucideIcons.mapPin;
  static const IconData map = LucideIcons.map;
  static const IconData delivery = LucideIcons.truck;
  static const IconData inbound = LucideIcons.packageOpen;
  static const IconData outbound = LucideIcons.packageMinus;
  static const IconData warehouseReturn = LucideIcons.archiveRestore;
  static const IconData declaration = LucideIcons.clipboardList;
  static const IconData calendar = LucideIcons.calendarDays;
  static const IconData time = LucideIcons.clock;
  static const IconData history = LucideIcons.history;
  static const IconData notes = LucideIcons.stickyNote;
  static const IconData message = LucideIcons.messageSquareText;
  static const IconData complaint = LucideIcons.messageSquareWarning;
  static const IconData mail = LucideIcons.mail;
  static const IconData lock = LucideIcons.lock;
  static const IconData notifications = LucideIcons.bell;
  static const IconData noNotifications = LucideIcons.bellOff;
  static const IconData image = LucideIcons.image;
  static const IconData pickImage = LucideIcons.imagePlus;
  static const IconData brokenImage = LucideIcons.imageOff;
  static const IconData addPhoto = LucideIcons.camera;

  // Sales, money and loyalty
  static const IconData cart = LucideIcons.shoppingCart;
  static const IconData addToCart = LucideIcons.shoppingCartPlus;
  static const IconData kpi = LucideIcons.goal;
  static const IconData leaderboard = LucideIcons.trophy;
  static const IconData promotion = LucideIcons.tags;
  static const IconData debt = LucideIcons.wallet;
  static const IconData payment = LucideIcons.banknote;
  static const IconData refund = LucideIcons.undo2;
  static const IconData receipt = LucideIcons.receiptText;
  static const IconData gift = LucideIcons.gift;
  static const IconData loyalty = LucideIcons.heartHandshake;
  static const IconData pointsUp = LucideIcons.arrowUpRight;
  static const IconData pointsDown = LucideIcons.arrowDownLeft;
}
