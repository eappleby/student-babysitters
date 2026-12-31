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
// answer, and other words a parent may use for it. An answer is HTML and may
// link to pages of the site.

(() => {
"use strict";

const GROUPS = [
  // The two sides have a photo, and are what /help shows, with their first questions. The rest are found by searching.
  // also is questions of another group that belong in it too.
  { id: "find-a-babysitter", name: "I need a babysitter", photo: "/help-parent.jpg", items: [
    ["who-are-the-babysitters", "Who are the babysitters?", "Students in 6th through 12th grade. Some watch kids on their own, some help while an adult is home, and some bring a parent along.", "age old teenager teen young grade"],
    ["how-do-i-book-a-babysitter", "How do I book a babysitter?", "Choose where, when and how many kids on <a href=\"/sitters\">Find a sitter</a>, then open a student's page and press Request. The student's parent accepts or declines, and you will get an email either way.", "hire request reserve find search schedule get sitter need"],
    ["what-is-a-mothers-helper", "What is a Mother's Helper?", "A student who watches or plays with your kids while you or another adult is at home.", "mothers helper adult home younger"],
    ["can-the-students-parent-come-along", "Can the student's parent come along?", "Yes. Some students babysit with a parent there, shown as Student + Parent. When two families do not know each other yet, the student's parent says before accepting whether they will come along.", "mom dad stay accompany supervise go too"],
    ["why-can-i-not-see-a-students-name-or-calendar", "Why can I not see a student's name or calendar?", "Your families are not connected yet. You see the grade, price, ages, training and about how far away, and you can still send a request. The rest opens when the student's parent accepts, or when you know that family or one they know.", "hidden locked missing details profile blank limited"],
    ["how-do-i-pay-the-babysitter", "How do I pay the babysitter?", "You pay the student directly, in whatever way you agree on with their parent. We do not handle payments.", "payment cash venmo zelle money tip credit card"],
    ["how-is-the-price-worked-out", "How is the price worked out?", "Each student's family sets a price per hour, and may add an amount for each additional kid. The total for the time you choose is shown before you request.", "rate hourly much charge total additional kid"],
    ["can-i-book-more-than-one-date", "Can I book more than one date?", "Yes. You can ask for several dates at once with the same sitter.", "multiple dates repeat weekly recurring every week regular"],
    ["how-do-i-tell-the-sitter-about-allergies-wifi-and-bedtime", "How do I tell the sitter about allergies, wifi and bedtime?", "Add it once under <a href=\"/house\">House info</a>. The sitter's parent sees it from when they accept until the day after the booking.", "emergency contacts medicine instructions food password house notes"],
    ["when-do-i-get-the-other-parents-phone-number", "When do I get the other parent's phone number?", "Once a booking is accepted, each parent sees the other's number on the booking. Until then, use Messages.", "call text contact number reach"],
    ["how-do-i-change-the-date-or-time-of-a-booking", "How do I change the date or time of a booking?", "Open the booking and press Change. If it was already accepted, the other parent has to agree by the time shown, or the booking is canceled.", "reschedule move edit different day later earlier"],
    ["how-do-i-cancel-a-booking", "How do I cancel a booking?", "Open the booking and press Cancel. Either parent can, until the booking is over, and the other is emailed. There is no fee, but please tell them as early as you can. After 5 bookings, families can see how many were completed.", "cancellation call off sick emergency refund penalty"],
    ["a-parent-has-not-answered-my-request", "A parent has not answered my request", "You can write to them from the booking, or ask another sitter meanwhile. A request that is not answered by its date expires.", "waiting pending reply respond ignored no response"],
    ["the-sitter-did-not-come", "The sitter did not come", "Call or text the parent, whose number is on the booking. If you cannot reach them or something worries you, press Report a concern on the booking.", "no show late never arrived missing did not show up"],
  ] },
  { id: "my-student-babysits", name: "My student babysits", photo: "/help-student.jpg", also: ["how-do-i-change-the-date-or-time-of-a-booking", "how-do-i-cancel-a-booking", "when-do-i-get-the-other-parents-phone-number", "who-sees-my-home-address"], items: [
    ["how-do-i-list-my-student", "How do I list my student?", "Open <a href=\"/family\">My students</a> and add them. You choose the ages they can watch, their price, how far they go and when they are free. You can stop partway and finish later.", "add child kid daughter son post create profile page babysitter become work sign up"],
    ["my-student-babysits-what-do-the-parents-do", "My student babysits. What do the parents do?", "The parents do everything, except the babysitting. They can go along too, and before accepting a family they do not know they say whether they will. Parents manage the accounts and respond to every request. All communication on Student Babysitters is parent to parent.", "responsible role parent manage message teen own account themselves"],
    ["what-age-or-grade-does-a-student-have-to-be", "What age or grade does a student have to be?", "In 6th through 12th grade. You decide whether your student is ready, and whether an adult should be there.", "minimum age start young too young 5th 7th 8th grade fifth 11 12 13 eleven twelve limit ready alone year old"],
    ["how-much-should-we-charge", "How much should we charge?", "That is up to you. Look at what students nearby ask, and think about age, experience and number of kids. You can change it at any time, and requests already sent keep the old price.", "set price rate hourly set going rate"],
    ["what-do-other-parents-see-about-a-student", "What do other parents see about a student?", "Families the parents know, or know through another family, see the student's first name, schools, calendar, referrals and what the parents wrote. Families with no connection see none of that unless a parent accepts their request. They see only the grade, price, ages, training and about how far away, and not the parent's name. The student's photo and home address are never shown.", "privacy private visible picture photo last name address"],
    ["can-i-choose-who-sees-my-students-page", "Can I choose who sees my student's page?", "Yes. In the student's page, under Who sees it, choose every family nearby, families at your schools or groups, or only families you know.", "limit restrict hide visibility only friends private"],
    ["how-do-i-set-when-my-student-is-free", "How do I set when my student is free?", "Open Availability for them under <a href=\"/family\">My students</a> and pick a date, or a first and last date. Their usual week is on the Hours step of their page.", "calendar availability hours schedule vacation busy"],
    ["how-do-i-share-my-students-page", "How do I share my student's page?", "Press Share for them under <a href=\"/family\">My students</a>. Anyone with the link can sign up and ask for your student. Pausing the page turns the link off until you unpause it.", "link send friends neighbors promote advertise"],
    ["how-do-i-pause-or-remove-my-students-page", "How do I pause or remove my student's page?", "Under <a href=\"/family\">My students</a>, open Edit for them and use the buttons under the steps. A paused page is hidden until you turn it back on. Removing it is for good.", "stop take down break delete hide temporarily"],
    ["how-do-referrals-work", "How do referrals work?", "A parent who hired a student can write one after the booking, and it shows on the student's page with their name. You can also ask a parent you know for one from the student's page.", "review reference recommendation rating feedback testimonial"],
  ] },
  { id: "joining", name: "Joining", items: [
    ["who-can-join", "Who can join?", "Parents and other adults who are 18 or older. Joining is by invitation for now. If nobody has invited you, <a href=\"/join\">ask to join</a> and we will email you when you can.", "sign up register create account invite invitation get access eligible"],
    ["how-long-is-the-waitlist", "How long is the waitlist?", "We let families in a few at a time, often one school at a time, so we cannot promise a date. We will email you when your spot is ready. If a parent who is already here invites you, you do not have to wait.", "waiting list when approved approval still not heard back"],
    ["my-spot-was-ready-but-i-cannot-sign-in", "My spot was ready, but I cannot sign in", "A spot is saved for 14 days. After that you go back on the waitlist, and we will email you when the next one is ready. If it has been less than 14 days, sign in with the same email address you gave when you asked to join.", "expired link does not work missed deadline waitlist"],
    ["how-do-i-log-in", "How do I log in?", "Enter your email address under <a href=\"/login\">Log in</a>. We email you a link and a code, and either one works. There is no password.", "sign in password forgot reset login code"],
    ["i-did-not-get-the-email-with-my-code", "I did not get the email with my code", "Look in spam or junk, and check that you used the address you joined with. Then ask for a new one. Only the newest code works.", "sign in log in code missing never arrived not receiving"],
    ["what-does-student-babysitters-cost", "What does Student Babysitters cost?", "Nothing. The site is free to use now, and we take no share of what you pay a babysitter.", "price fee free charge subscription membership money commission"],
  ] },
  { id: "safety", name: "Safety and privacy", items: [
    ["are-babysitters-or-parents-background-checked", "Are babysitters or parents background checked?", "No. You see which families you know, how often a student has sat here, and referrals by name. Talk with the student's parent before you decide.", "vetted verified screened safe safety criminal trust identity"],
    ["how-do-i-report-a-concern", "How do I report a concern?", "If a child is in danger, call 911 first. Then press Report a concern on the booking, the student's page or the parent's page. If you cannot get to it, <a href=\"/contact\">write to us</a>.", "complain complaint unsafe inappropriate abuse problem worried"],
    ["how-do-i-block-a-parent", "How do I block a parent?", "Open their page and press Block. Neither of you will see the other's students or be able to write, and any booking coming up between you is canceled.", "stop harass unwanted messages"],
    ["who-sees-my-home-address", "Who sees my home address?", "Only the sitter's parent, once they accept a booking at your home. Before that they see the town and ZIP code. A babysitter's address is never shown to other parents.", "street location private where live"],
    ["can-i-hide-my-last-name", "Can I hide my last name?", "Yes. In your <a href=\"/account\">profile</a>, check the box to show other parents only your first name and last initial. A parent you have a booking with still sees your full name.", "full name initial private"],
  ] },
  { id: "account", name: "Your account", items: [
    ["can-both-parents-use-the-account", "Can both parents use the account?", "Yes. Add the second parent in your <a href=\"/account\">profile</a>. They get an email, and sign in with their own address.", "spouse husband wife partner share co-parent two mom dad"],
    ["how-do-i-add-or-correct-a-school", "How do I add or correct a school?", "Under <a href=\"/kids\">Kids and schools</a>. If your school or group is not on the list, you can add it.", "missing school not listed church group league grade kid"],
    ["how-do-i-say-which-parents-i-know", "How do I say which parents I know?", "Open <a href=\"/parents\">Parents</a>. It lists parents you may know, with a check to say you do. You can also search for someone by first and last name.", "connect friend connection add contact find people"],
    ["how-do-i-invite-another-parent", "How do I invite another parent?", "Open <a href=\"/parents/invitations\">Invite a parent</a> and enter their email address. They can join without waiting.", "refer friend invitation send"],
    ["how-do-i-get-fewer-emails", "How do I get fewer emails?", "Choose which ones you get under <a href=\"/emails\">Emails</a>, or use Unsubscribe at the end of any email. Sign-in codes, date changes to answer and cancellations are always sent.", "unsubscribe stop notifications settings too many turn off"],
    ["how-do-i-delete-my-account", "How do I delete my account?", "Press Delete account in your <a href=\"/account\">profile</a>.", "close remove cancel account leave erase data"],
    ["is-there-an-app", "Is there an app?", "Not yet. The site works in your phone's browser, and you can add it to your Home Screen from there.", "iphone android ios ipad download mobile app store google play"],
    ["who-runs-student-babysitters", "Who runs Student Babysitters?", "On The Vine Media, LLC, in Brooklyn, New York.", "company owner behind about us made"],
  ] },
].map((g) => ({ ...g, items: g.items.map(([id, q, a, also]) => ({ id, q, a, also })) }));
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
  .replace(/\b(?:log|sign)(?:ging|ed|ing)?[ -]?in\b/g, "login").replace(/\bwait(?:ing)?[ -]list\b/g, "waitlist").split(/[^a-z0-9]+/)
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
  return INDEX.map((x) => ({ item: x.item, n: words.reduce((n, w) => n + weight(w) * Math.max(has(x.q, w), 0.85 * has(x.also, w), 0.4 * has(x.a, w)), 0) / (total || 1) }));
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

/** A page under /help, or nothing for an address that is not one: its title, what a search engine says under it, and what goes below the search. */
function page(id, icon = () => "") {
  const back = '<a class="to-help" href="/help">' + icon("back") + "Help</a>";
  if (!id) return { title: "Help", about: "Answers for parents who need a babysitter, and for parents whose student babysits.",
    html: '<div class="sides">' + GROUPS.filter((g) => g.photo).map((g) => '<section><h2><a href="/help/' + g.id + '">' + g.name + '</a></h2><div class="side"><img src="' + g.photo + '" alt="" width="1200" height="600"><div>' + listOf(g.items.slice(0, 5)) +
      '<a class="view-more" href="/help/' + g.id + '">View more<span class="sr"> under ' + g.name + "</span>" + icon("right") + "</a></div></div></section>").join("") + "</div>" };
  const group = GROUPS.find((g) => g.photo && g.id === id);
  if (group) return { title: group.name, about: group.items.slice(0, 3).map((x) => x.q).join(" "), html: back + "<h1>" + group.name + "</h1>" + listOf(group.all) };
  const one = ALL.find((x) => x.id === id);
  if (!one) return null;
  const text = one.a.replace(/<[^>]+>/g, "");
  // Those closest to it in words, then the ones listed nearest to it in its group.
  const { items } = GROUPS.find((g) => g.items.includes(one));
  const by = (x) => Math.abs(items.indexOf(x) - items.indexOf(one));
  const others = [...new Set([...find(one.q, 3), ...[...items].sort((a, b) => by(a) - by(b))])].filter((x) => x !== one).slice(0, 4);
  return { title: one.q, about: text.length > 155 ? text.slice(0, 155).replace(/\s+\S*$/, "") + "..." : text,
    html: back + "<article><h1>" + one.q + '</h1><p class="answer">' + one.a + '</p></article><p class="sub block-s">Still need help? <a href="/contact">Contact us</a></p><section class="others"><h2>Other questions that may help</h2>' + listOf(others) + "</section>" };
}

const seek = (text = "", icon = () => "") => '<form class="seek" role="search" novalidate><label class="big-find"><span class="sr">Search for an answer</span>' + icon("sitters") +
  '<input type="search" name="ask" maxlength="200" autocomplete="off" placeholder="Ask a question" value="' + text + '"></label><button class="btn primary" type="submit">Search</button></form>';
/** The search over a page. text is what was searched for, made safe already. */
const around = (id, html, text, icon) => '<div class="band' + (id ? " slim" : "") + '">' + (id ? "" : "<h1>How can we help?</h1>") + seek(text, icon) + '</div><div class="block">' + html + "</div>";

globalThis.studentBabysittersHelp = { around, sides: GROUPS.filter((g) => g.photo), all: ALL, find, listOf, page };
})();
