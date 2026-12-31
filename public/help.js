// Student Babysitters. The questions under /help, and how one typed there or
// on the contact page is matched to them. That is done in the browser, so what
// someone types while looking is never sent anywhere.
//
// Each question has a page of its own, /help/<id>, which app.js shows and
// functions/_help.js writes into the answer to the first request, so a
// search engine reads the same page. page() makes it for both.
//
// To add a question, add a line to a group: an id made of the question's words
// that never changes, since links and search engines have it, the question, the
// answer, other words a parent may use for it, and the pages it is about.
//
// An answer is written for a parent who does not use the site yet, as Evan
// writes: it answers in the first sentence, then says how the site works around
// that, as we and you. A line break starts a paragraph. It has no links, which go
// in their own box under it.

(() => {
"use strict";

const GROUPS = [
  // The two sides have a photo, and are what /help shows, with their first questions. The rest are found by searching.
  // also is questions of another group that belong in it too.
  { id: "find-a-babysitter", name: "I need a babysitter", photo: "/help-parent.jpg", items: [
    ["who-are-the-babysitters", "Who are the babysitters?",
      "The babysitters are students in 6th through 12th grade who live near you. Their parents list them on Student Babysitters and answer every request, so you'll always be making plans with another parent.\nEvery student is a little different. Some watch kids on their own, some help out while you're home (we call that a Mother's Helper), and some bring a parent along. You'll see each student's grade, price, the ages they can watch and any training they have, so you can choose who fits your family.",
      "age old teenager teen young grade", [["Find a sitter", "/sitters"]]],
    ["how-do-i-book-a-babysitter", "How do I book a babysitter?",
      "You tell us where, when and how many kids you have, and we'll show you students nearby along with the total price for that time. When you find someone you like, open their page and send a request.\nThe request goes to the student's parent, who can accept or decline, and we'll email you as soon as they answer. Nothing is booked until they accept. Student Babysitters is parent to parent, so you'll write a short message with your request, and the two of you can talk it through from there.",
      "hire request reserve find search schedule get sitter need", [["Find a sitter", "/sitters"], ["Bookings", "/bookings"]]],
    ["what-is-a-mothers-helper", "What is a Mother's Helper?",
      "A Mother's Helper is a student who plays with your kids while you or another adult is home. It's a nice way to get some work done or make dinner, and it lets a younger student get experience before babysitting on their own.\nOn Student Babysitters, each student's parents choose whether their student babysits on their own, is a Mother's Helper, or comes with a parent. You can filter your search to see only the students who help out this way.",
      "mothers helper adult home younger", [["Find a sitter", "/sitters"]]],
    ["can-the-students-parent-come-along", "Can the student's parent come along?",
      "Yes, and we think it's a great way for two families to meet. Some students always babysit with a parent there, and you'll see them listed as Student + Parent.\nIf your family and the student's family don't know each other yet, we ask the student's parent whether they'd like to come along before they accept your request. We recommend it the first time, and you'll know their answer before the day comes.",
      "mom dad stay accompany supervise go too", [["Find a sitter", "/sitters"]]],
    ["why-can-i-not-see-a-students-name-or-calendar", "Why can I not see a student's name or calendar?",
      "We keep most of a student's page private until there's a connection between your two families. You can still see their grade, price, the ages they watch, their training and about how far away they are, which is enough to send a request.\nYou'll see the rest (e.g. their first name, schools, calendar and referrals) once their parent accepts, or if you know that family or a family they know. That's why it helps to tell us which parents you know when you join. The more families you know, the more you'll see.",
      "hidden locked missing details profile blank limited", [["Find a sitter", "/sitters"], ["Parents", "/parents"]]],
    ["how-do-i-pay-the-babysitter", "How do I pay the babysitter?",
      "You pay the student directly, in whatever way works for you and their parent (e.g. cash or Venmo). Student Babysitters doesn't handle payments, and we don't take any part of what the student earns.\nYou'll see the total price before you send a request, so there are no surprises when it's time to pay.",
      "payment cash venmo zelle money tip credit card", [["Find a sitter", "/sitters"]]],
    ["how-is-the-price-worked-out", "How is the price worked out?",
      "Each student's family sets their own price per hour, and some add a little more for each additional kid. When you search on Student Babysitters, we do the math for you and show the total for your date, time and number of kids.\nThat total is what you'll see before you send your request, and it stays the same even if the family changes their price later. We don't add any fees.",
      "rate hourly much charge total additional kid", [["Find a sitter", "/sitters"]]],
    ["can-i-book-more-than-one-date", "Can I book more than one date?",
      "Yes, you can book the same student as often as you'd like. Each request on Student Babysitters is for one date, so if you need help on a few different days, you would send a request for each one. That way their parent can say yes to the days that work, even if one of them doesn't.\nWe don't have repeating bookings yet (e.g. every Tuesday), but once you've found a student your kids love, it only takes a moment to ask again.",
      "multiple dates repeat weekly recurring every week regular", [["Find a sitter", "/sitters"], ["Bookings", "/bookings"]]],
    ["how-do-i-tell-the-sitter-about-allergies-wifi-and-bedtime", "How do I tell the sitter about allergies, wifi and bedtime?",
      "You write it down once and we take care of sharing it. Student Babysitters has a page called House info for the things a babysitter needs to know, like allergies, the wifi password, bedtime and who to call in an emergency.\nThe student's parent can see it from the time they accept your booking until the day after, and they can go over it with their student before the day comes. Other parents can't see it, and you won't have to type it out again for the next booking.",
      "emergency contacts medicine instructions food password house notes", [["House info", "/house"]]],
    ["when-do-i-get-the-other-parents-phone-number", "When do I get the other parent's phone number?",
      "You'll each see the other parent's phone number as soon as a booking is accepted. That way you can call or text about the details, or reach each other while the student is babysitting.\nUntil then, you can write to each other about the request on Student Babysitters. We don't show anyone's phone number before there's a booking.",
      "call text contact number reach", [["Bookings", "/bookings"], ["Messages", "/messages"]]],
    ["how-do-i-change-the-date-or-time-of-a-booking", "How do I change the date or time of a booking?",
      "Plans change, and either parent can suggest a new date or time from the booking. If the booking was already accepted, the other parent needs to agree to the change.\nWe'll email them right away and show both of you the time they need to answer by. If they don't agree by then, the booking is canceled, so nobody is left wondering whether it's still on.",
      "reschedule move edit different day later earlier", [["Bookings", "/bookings"]]],
    ["how-do-i-cancel-a-booking", "How do I cancel a booking?",
      "Either parent can cancel from the booking, at any time until it's over, and we'll email the other parent right away. There's no fee, but please let them know as early as you can, since a student may have turned down other plans.\nStudent Babysitters is built on families counting on each other, so once a family has had 5 bookings, other parents can see what percentage of them were completed.",
      "cancellation call off sick emergency refund penalty", [["Bookings", "/bookings"]]],
    ["a-parent-has-not-answered-my-request", "A parent has not answered my request",
      "Every request on Student Babysitters goes to the student's parent, and we email them as soon as you send it. Some parents are quick and others need a day to check with their student, so a friendly message is a good first step.\nYou're also welcome to ask another student while you wait. If nobody answers by the date you asked for, the request expires and there's nothing more you need to do.",
      "waiting pending reply respond ignored no response", [["Bookings", "/bookings"], ["Find a sitter", "/sitters"]]],
    ["the-sitter-did-not-come", "The sitter did not come",
      "Please call or text the student's parent first. You'll have their phone number on the booking once it's accepted, and since parents arrange everything on Student Babysitters, they're the best person to tell you what happened.\nIf you can't reach them or something doesn't feel right, report it from the booking and we'll look into it. We don't tell the other parent who reported it.",
      "no show late never arrived missing did not show up", [["Bookings", "/bookings"], ["Contact us", "/contact"]]],
  ] },
  { id: "my-student-babysits", name: "My student babysits", photo: "/help-student.jpg", also: ["how-do-i-change-the-date-or-time-of-a-booking", "how-do-i-cancel-a-booking", "when-do-i-get-the-other-parents-phone-number", "who-sees-my-home-address"], items: [
    ["how-do-i-list-my-student", "How do I list my student?",
      "You create the account as the parent, and then add a page for your student. You choose the ages they can watch, their price, how far they'll go and when they're free, and you can write a little about them. If you run out of time, you can stop partway and finish later.\nYour student doesn't need an account. Requests from other parents come to you, and nothing is booked until you accept.",
      "add child kid daughter son post create profile page babysitter become work sign up", [["My students", "/family"], ["Ask to join", "/join"]]],
    ["my-student-babysits-what-do-the-parents-do", "My student babysits. What do the parents do?",
      "The parents do everything except the babysitting! You create your student's page, answer requests, talk with the other parent and decide which bookings to accept. All communication on Student Babysitters is parent to parent.\nYou can go along too. When a family you don't know asks for your student, we'll ask whether you'd like to be there before you accept, and we recommend it the first time.",
      "responsible role parent manage message teen own account themselves", [["My students", "/family"], ["Bookings", "/bookings"]]],
    ["what-age-or-grade-does-a-student-have-to-be", "What age or grade does a student have to be?",
      "Students can be listed on Student Babysitters from 6th through 12th grade. Within that, you know your student best, so it's up to you to decide when they're ready and what they're ready for.\nA younger student can start as a Mother's Helper, where an adult is home the whole time, or you can go along with them. You also choose which ages they can watch. It's a good idea to check whether your state has its own rules about babysitting age.",
      "minimum age start young too young 5th 7th 8th grade fifth 11 12 13 eleven twelve limit ready alone year old", [["My students", "/family"]]],
    ["how-much-should-we-charge", "How much should we charge?",
      "That's up to you and your student. When you set up their page you'll choose a price per hour, and you can add a little more for each additional kid. Families see the total before they send a request, so you won't need to have an awkward conversation about money.\nPrices vary quite a bit by neighborhood, so take a look at what other students nearby charge and think about your student's age and experience. You can change the price at any time, and requests you already have keep the old price.",
      "set price rate hourly set going rate", [["My students", "/family"], ["Find a sitter", "/sitters"]]],
    ["what-do-other-parents-see-about-a-student", "What do other parents see about a student?",
      "It depends on whether your families are connected. Parents you know, or who know a family you know, can see your student's first name, schools, calendar, referrals and what you wrote about them.\nA family with no connection to yours sees much less: your student's grade, price, the ages they watch, their training and about how far away they are. They don't see your student's name or yours unless you accept their request. We never show a photo or home address of a student to other parents, no matter how well you know them.",
      "privacy private visible picture photo last name address", [["My students", "/family"], ["Privacy Policy", "/privacy"]]],
    ["can-i-choose-who-sees-my-students-page", "Can I choose who sees my student's page?",
      "Yes. When you set up your student's page, you choose whether it's for every family nearby, only families at your schools or groups, or only families you know. You can change your mind at any time.\nEven if you choose every family nearby, a family with no connection to yours only sees a short version of the page, without your student's name.",
      "limit restrict hide visibility only friends private", [["My students", "/family"]]],
    ["how-do-i-set-when-my-student-is-free", "How do I set when my student is free?",
      "You start with your student's usual week (e.g. Tuesdays after school and Saturday evenings), and then you can add or block any dates that are different, like a vacation or a big test.\nOther parents search by date and time, so keeping this up to date means you'll mostly hear from families when your student can say yes. You still approve every request.",
      "calendar availability hours schedule vacation busy", [["My students", "/family"]]],
    ["how-do-i-share-my-students-page", "How do I share my student's page?",
      "Every student's page on Student Babysitters has its own link that you can send to neighbors, friends or your class chat. Anyone who opens it can sign up without waiting and ask for your student, which makes it an easy way to get their first few bookings.\nYou're still the one who approves each request. If you pause your student's page, the link stops working until you turn the page back on.",
      "link send friends neighbors promote advertise", [["My students", "/family"]]],
    ["how-do-i-pause-or-remove-my-students-page", "How do I pause or remove my student's page?",
      "You can pause your student's page whenever they need a break, like during exams or a sports season. Nobody will find them in a search while it's paused, and everything will be there when you turn it back on.\nYou can also remove the page if your student is finished babysitting. That one can't be undone, so if you're not sure, we'd suggest pausing it instead.",
      "stop take down break delete hide temporarily", [["My students", "/family"]]],
    ["how-do-referrals-work", "How do referrals work?",
      "A referral is a short note from a parent who knows your student, and it's one of the best ways to help another family feel comfortable. It shows on your student's page with the name of the parent who wrote it.\nAfter a booking, the parent who hired your student can write one. If your student is just getting started, you can also ask a parent who already knows them (e.g. a neighbor they've babysat for) to write the first one.",
      "review reference recommendation rating feedback testimonial", [["My students", "/family"]]],
  ] },
  { id: "joining", name: "Joining", items: [
    ["who-can-join", "Who can join?",
      "Student Babysitters is for parents and other adults who are 18 or older. You can join to find a babysitter, to list a student who babysits, or both. Students don't have accounts of their own.\nWe're letting families in by invitation for now, so we can start with small groups of parents who know each other. If a parent invites you, you can join right away. If not, just tell us your name, email and school, and we'll email you when your spot is ready.",
      "sign up register create account invite invitation get access eligible", [["Ask to join", "/join"]]],
    ["how-long-is-the-waitlist", "How long is the waitlist?",
      "We wish we could give you a date, but it depends on where you are. We're letting families in a few at a time, often one school at a time, because Student Babysitters works best when you already know some of the other parents.\nWe'll email you as soon as your spot is ready. If a parent you know is already a member, ask them to invite you and you won't have to wait.",
      "waiting list when approved approval still not heard back", [["Ask to join", "/join"]]],
    ["my-spot-was-ready-but-i-cannot-sign-in", "My spot was ready, but I cannot sign in",
      "We save your spot for 14 days after we email you, and then offer it to the next family. If it's been longer than that, you're back on the waitlist and we'll email you again when the next spot is ready.\nIf it hasn't been 14 days, make sure you're using the same email address you gave us when you asked to join. If that doesn't work, let us know and we'll help.",
      "expired link does not work missed deadline waitlist", [["Log in", "/login"], ["Contact us", "/contact"]]],
    ["how-do-i-log-in", "How do I log in?",
      "You don't need a password. Enter the email address you joined with, and we'll send you an email with a link and a code. Use whichever is easier.\nIf you don't have an account yet, you'll need an invitation from another parent or a spot from our waitlist first. Asking to join only takes your name, email and school.",
      "sign in password forgot reset login code", [["Log in", "/login"], ["Ask to join", "/join"]]],
    ["i-did-not-get-the-email-with-my-code", "I did not get the email with my code",
      "It usually arrives within a minute or so. If it doesn't, check your spam folder and make sure you typed the same address you joined with. You can ask for another one, but only the newest code will work.\nIf you haven't joined Student Babysitters yet, that's probably why. For your privacy, we don't say on the page whether an email address has an account. Ask to join and we'll email you when your spot is ready.",
      "sign in log in code missing never arrived not receiving", [["Log in", "/login"], ["Ask to join", "/join"], ["Contact us", "/contact"]]],
    ["what-does-student-babysitters-cost", "What does Student Babysitters cost?",
      "Student Babysitters is free to use, both for parents who need a babysitter and for families whose student babysits. You only pay the student for their time.\nYou pay them directly, and we don't add a fee or take any part of it.",
      "price fee free charge subscription membership money commission", [["Ask to join", "/join"], ["Find a sitter", "/sitters"]]],
  ] },
  { id: "safety", name: "Safety and privacy", items: [
    ["are-babysitters-or-parents-background-checked", "Are babysitters or parents background checked?",
      "No, we don't do background checks on students or parents. Student Babysitters is built around something different, which is other parents you know. You can see when a family is connected to yours, how many times a student has babysat through the site, and referrals with the name of the parent who wrote them.\nNone of that takes the place of your own judgment. We recommend talking with the other parent before the first booking, meeting the student, and having their parent come along or staying home yourself the first time.",
      "vetted verified screened safe safety criminal trust identity", [["Find a sitter", "/sitters"], ["Terms", "/terms"]]],
    ["how-do-i-report-a-concern", "How do I report a concern?",
      "If a child is in danger, call 911 first.\nThen please tell us. You can report a concern from a booking, a student's page or a parent's page, and we read every one. We don't tell the other parent who reported it. You don't need an account to reach us either, and you can always write to us on our contact page.",
      "complain complaint unsafe inappropriate abuse problem worried", [["Contact us", "/contact"]]],
    ["how-do-i-block-a-parent", "How do I block a parent?",
      "Open that parent's page and choose Block. You won't be able to message each other or see each other's students, and any upcoming booking between you is canceled.\nWe want every parent on Student Babysitters to feel comfortable, so you don't need to give a reason. If something happened that we should know about, please report it as well.",
      "stop harass unwanted messages", [["Parents", "/parents"], ["Contact us", "/contact"]]],
    ["who-sees-my-home-address", "Who sees my home address?",
      "Only the parent of the student who's coming to your home, and only after they accept your booking. Before that, they see your town and ZIP code so they can decide whether it's close enough.\nIf your student is the one babysitting, other parents never see your address. They only see about how far away you are.",
      "street location private where live", [["Profile", "/account"], ["Privacy Policy", "/privacy"]]],
    ["can-i-hide-my-last-name", "Can I hide my last name?",
      "Yes. We show full names by default because it helps parents recognize each other from school, but you can choose to show only your first name and last initial.\nThere's one exception. Once you have a booking with another parent, you'll see each other's full names, since you should both know who you're making plans with.",
      "full name initial private", [["Profile", "/account"]]],
  ] },
  { id: "account", name: "Your account", items: [
    ["can-both-parents-use-the-account", "Can both parents use the account?",
      "Yes, and we recommend it, since it helps to have two people who can answer a request. You add the other parent from your profile, and they'll get an email to join you.\nYou'll each sign in with your own email address and see the same bookings, messages and students. Neither of you needs to share a password, because we don't use them.",
      "spouse husband wife partner share co-parent two mom dad", [["Profile", "/account"]]],
    ["how-do-i-add-or-correct-a-school", "How do I add or correct a school?",
      "When you join, you tell us which schools your kids go to, along with groups like a sports league or a place of worship. That's how we show you other parents you may already know.\nYou can change them at any time. If yours isn't on the list, you can add it yourself and use it right away. If something about a school looks wrong, send us a note and we'll fix it.",
      "missing school not listed church group league grade kid", [["Kids and schools", "/kids"], ["Contact us", "/contact"]]],
    ["how-do-i-say-which-parents-i-know", "How do I say which parents I know?",
      "We'll show you a list of parents you may know, based on your kids' schools and the other parents you know, and you check off the ones you do. You can also search for someone by first and last name.\nThis is the heart of Student Babysitters. When two families know each other, they can see each other's students in full, and so can the families who know them. It's how you find out that a parent you see at drop off has an older kid who babysits.",
      "connect friend connection add contact find people", [["Parents", "/parents"]]],
    ["how-do-i-invite-another-parent", "How do I invite another parent?",
      "Any member can invite another parent with just their email address. We'll send them an email that says it's from you, and they can join right away without going on the waitlist.\nStudent Babysitters gets better with each family you know on it, so your class chat or your neighbors are a great place to start.",
      "refer friend invitation send", [["Invite a parent", "/parents/invitations"]]],
    ["how-do-i-get-fewer-emails", "How do I get fewer emails?",
      "You decide which emails you get, and you can turn them off one at a time or all at once. There's also an unsubscribe link at the bottom of every email.\nThere are a few we always send because another family is counting on you, like when a booking is canceled or someone asks to change the date. The codes you use to sign in are always sent too.",
      "unsubscribe stop notifications settings too many turn off", [["Emails", "/emails"]]],
    ["how-do-i-delete-my-account", "How do I delete my account?",
      "You can delete your account from your profile at any time, and you don't need to ask us. It removes your account, your student's page and your messages, and cancels any upcoming bookings.\nIf you only want a break, you can pause your student's page and turn off emails instead, and everything will be there when you come back.",
      "close remove cancel account leave erase data", [["Profile", "/account"], ["Privacy Policy", "/privacy"]]],
    ["is-there-an-app", "Is there an app?",
      "Not yet. Student Babysitters works in the browser on your phone, tablet or computer, so there's nothing to download.\nIf you'd like it to feel more like an app, you can add it to your Home Screen from your phone's browser and open it from there.",
      "iphone android ios ipad download mobile app store google play", [["Find a sitter", "/sitters"]]],
    ["who-runs-student-babysitters", "Who runs Student Babysitters?",
      "Student Babysitters is run by On The Vine Media, LLC, a small company in Brooklyn, New York. It was started by a parent who wanted an easier way for families at the same schools to help each other out.\nIf you have a question or an idea, please write to us. We'd love to hear from you!",
      "company owner behind about us made", [["Contact us", "/contact"]]],
  ] },
].map((g) => ({ ...g, items: g.items.map(([id, q, a, also, links]) => ({ id, q, a, also, links })) }));
const ALL = GROUPS.flatMap((g) => g.items);
for (const g of GROUPS) g.all = [...g.items, ...(g.also || []).map((id) => ALL.find((x) => x.id === id))];

// Words that say nothing about what is asked.
const SMALL = new Set("a about after all am an and any are as at be been before but by can cannot could did do does dont for from get got had has have having he hello help hi how i id if im in into is isnt it its just know let like me my need new now of on one or our out please question she so some someone student students sitter sitters babysit babysits babysitting babysitter babysitters thank thanks that the their them then there they this to too up us use using want was way we what when where which who why will with would you your".split(" "));
// Different words for one thing.
const SAME = {};
for (const line of ["cancel canceled cancelled cancellation cancelation canceling", "pay paid payment venmo zelle cash paypal", "price rate cost fee charge much", "login signin password", "waitlist waiting waited wait", "book hire reserve", "kid child children son daughter",
  "mom mother dad father parent mothers", "photo picture pic image", "delete close erase", "change reschedule move edit switch", "review referral reference recommendation", "background vetted verified screened check", "invite invitation", "message write", "phone number",
  "calendar availability available schedule", "school schools", "email mail emails", "free", "teen teenager", "second spouse husband wife partner", "report complain complaint concern", "address street"]) {
  const [first, ...rest] = line.split(" ");
  for (const w of rest) SAME[w] = first;
}
const stem = (w) => (w.length > 4 ? w.replace(/(?:ies)$/, "y").replace(/(?:ing|ed|es|s)$/, "") : w.length > 3 ? w.replace(/s$/, "") : w);
/** The one word used here for it and others like it, also with a typing mistake in it. */
const plain = (w) => SAME[w] || SAME[stem(w)] || (w.length > 6 && SAME[Object.keys(SAME).find((x) => near(x, w))]) || w;
/** What a text is about, as plain words. */
const wordsOf = (text) => [...new Set(text.replace(/<[^>]+>/g, " ").normalize("NFKD").toLowerCase().replace(/[\u0300-\u036f'\u2019]/g, "")
  .replace(/\b(?:is )?(?:it|this|the site) free\b/g, "commission").replace(/\b(?:log|sign)(?:ging|ed|ing)?[ -]?in\b/g, "login").replace(/\bwait(?:ing)?[ -]list\b/g, "waitlist").split(/[^a-z0-9]+/)
  .filter((w) => w.length > 1 && !SMALL.has(w)).map((w) => stem(plain(w))))];

const INDEX = ALL.map((item) => ({ item, q: wordsOf(item.q), also: wordsOf(item.also), a: wordsOf(item.a) }));
const seenIn = new Map();
for (const x of INDEX) for (const w of new Set([...x.q, ...x.also, ...x.a])) seenIn.set(w, (seenIn.get(w) || 0) + 1);
const weight = (w) => Math.log(1 + INDEX.length / (seenIn.get(w) || 1));

/** Whether two words are one letter apart, which is most typing mistakes, counting two letters swapped as one. */
function near(a, b) {
  if (Math.min(a.length, b.length) < 5 || Math.abs(a.length - b.length) > 1) return false;
  let i = 0;
  while (i < a.length && a[i] === b[i]) i++;
  const [x, y] = [a.slice(i), b.slice(i)];
  return x.slice(1) === y || x === y.slice(1) || x.slice(1) === y.slice(1) || (x[0] === y[1] && x[1] === y[0] && x.slice(2) === y.slice(2));
}
const has = (list, w) => (list.includes(w) ? 1 : list.some((x) => near(x, w) || (w.length > 3 && x.startsWith(w))) ? 0.8 : 0);

/** How well each question answers a few words, from 0 to 1. */
function score(words) {
  // A word that is nowhere here still counts against a match, or one common word in a sentence about something else would do.
  const known = words.map((w) => [w, seenIn.has(w) || [...seenIn.keys()].some((x) => near(x, w) || (w.length > 3 && x.startsWith(w)))]);
  const total = known.reduce((n, [w, is]) => n + (is ? weight(w) : 2.4), 0);
  return INDEX.map((x) => ({ item: x.item, n: words.reduce((n, w) => n + weight(w) * Math.max(has(x.q, w), 0.85 * has(x.also, w), 0.3 * has(x.a, w)), 0) / (total || 1) }));
}

/** The questions that most likely answer a text, best first, or none. A long text is taken a sentence at a time. */
function find(text, most = 5) {
  const best = new Map();
  for (const part of [text, ...text.split(/[.!?\n]+/)]) {
    const words = wordsOf(part);
    if (!words.length) continue;
    for (const { item, n } of score(words)) if (n > (best.get(item) || 0)) best.set(item, n);
  }
  const found = [...best].sort((a, b) => b[1] - a[1]);
  const top = found.length ? found[0][1] : 0;
  return top < 0.42 ? [] : found.filter(([, n]) => n >= Math.max(0.36, top * 0.6)).slice(0, most).map(([item]) => item);
}

const listOf = (items) => '<ul class="ask-list">' + items.map((x) => '<li><a href="/help/' + x.id + '">' + x.q + "</a></li>").join("") + "</ul>";

const paragraphs = (x) => x.a.split("\n").map((p) => "<p>" + p + "</p>").join("");
// Pages anyone can read. The rest a guest sees in the demo, which needs no account.
const OPEN = ["/join", "/login", "/contact", "/privacy", "/terms"];
/** The pages an answer is about, apart from the answer. */
function linksOf(x, guest) {
  const links = x.links.filter(([, href]) => guest || !["/join", "/login"].includes(href));
  if (!links.length) return "";
  const demo = guest && links.some(([, href]) => !OPEN.includes(href));
  return '<section class="go-see"><h2>See it on the site</h2>' + (demo ? "<p>Our demo has sample families, so you can look around without an account.</p>" : "") + "<ul>" +
    links.map(([name, href]) => '<li><a href="' + (guest && !OPEN.includes(href) ? "/demo" + href + '">' + name + " in the demo" : href + '">' + name) + "</a></li>").join("") + "</ul></section>";
}

/** A page under /help, or nothing for an address that is not one: its title, what a search engine says under it, and what goes below the search. */
function page(id, icon = () => "", guest = true) {
  const back = '<a class="to-help" href="/help">' + icon("back") + "Help</a>";
  if (!id) return { title: "Help", about: "Answers for parents who need a babysitter, and for parents whose student babysits.",
    html: '<div class="sides">' + GROUPS.filter((g) => g.photo).map((g) => '<section><h2><a href="/help/' + g.id + '">' + g.name + '</a></h2><div class="side"><img src="' + g.photo + '" alt="" width="1200" height="600"><div>' + listOf(g.items.slice(0, 5)) +
      '<a class="view-more" href="/help/' + g.id + '">View more<span class="sr"> under ' + g.name + "</span>" + icon("right") + "</a></div></div></section>").join("") + "</div>" };
  const group = GROUPS.find((g) => g.photo && g.id === id);
  if (group) return { title: group.name, about: group.items.slice(0, 3).map((x) => x.q).join(" "), html: back + "<h1>" + group.name + "</h1>" + listOf(group.all) };
  const one = ALL.find((x) => x.id === id);
  if (!one) return null;
  const text = one.a.replace(/\n/g, " ");
  // Those closest to it in words, then the ones listed nearest to it in its group.
  const { items } = GROUPS.find((g) => g.items.includes(one));
  const by = (x) => Math.abs(items.indexOf(x) - items.indexOf(one));
  const others = [...new Set([...find(one.q, 3), ...[...items].sort((a, b) => by(a) - by(b))])].filter((x) => x !== one).slice(0, 4);
  return { title: one.q, about: text.length > 155 ? text.slice(0, 155).replace(/\s+\S*$/, "") + "..." : text,
    html: back + "<article><h1>" + one.q + '</h1><div class="answer">' + paragraphs(one) + "</div></article>" + linksOf(one, guest) + '<p class="sub block-s">Still need help? <a href="/contact">Contact us</a></p><section class="others"><h2>Other questions that may help</h2>' + listOf(others) + "</section>" };
}

const seek = (text = "", icon = () => "") => '<form class="seek" role="search" novalidate><label class="big-find"><span class="sr">Search for an answer</span>' + icon("sitters") +
  '<input type="search" name="ask" maxlength="200" autocomplete="off" placeholder="Ask a question" value="' + text + '"></label><button class="btn primary" type="submit">Search</button></form>';
/** The search over a page. text is what was searched for, made safe already. */
const around = (id, html, text, icon) => '<div class="band' + (id ? " slim" : "") + '">' + (id ? "" : "<h1>How can we help?</h1>") + seek(text, icon) + '</div><div class="block">' + html + "</div>";

globalThis.studentBabysittersHelp = { paragraphs, around, sides: GROUPS.filter((g) => g.photo), all: ALL, find, listOf, page };
})();
