# Security

What the site protects, from whom, and what the reviews of 2026-12-26,
2026-12-29 and 2027-01-01 found.
`tests/attack.test.mjs` tries each attack here again on every `npm test`.

## What matters most

A student's page says a first name, a grade, a parent's name, schools, and
when they are free. The worst outcome is an adult using it to find or reach
a student. Next is a family's address and house info: their kids' names,
what they are allergic to, and the wifi password.

## Who might try

* **A member who should not be one.** Somebody approved them, so they are
  past the door. Most of what was found is about them.
* **A stranger**, with no account.
* **Someone with a member's email account**, who can sign in as them.

## Found and fixed

| What could be done | How bad | Now |
| --- | --- | --- |
| Find a student's home, to about a block, from 37 yes or no answers to "comes to your home" | High | Measured from a random point up to a third of a mile away that nobody is shown. How far away a sitter is comes in whole miles from the same point |
| Take every student in the country in one search with no address | High | Such a search is from home, or finds only families at the same schools and ones they know |
| Join to collect local parents' names | Medium | The names say nothing of a student or where anyone lives. The list is only of a member's own schools and parents known to parents they know, 60 at a time, and counts as a look. A new account can have 5 schools, and the admin hears at the fourth. A search needs a whole name, 20 a day when new. A parent can show a last initial, and is then not found |
| Match a parent's name to a student on a short page | Medium | The page has no name or id of the parent, and nothing on it changes with what the reader says about a parent. A request or message from it is a conversation of its own until the parent replies. Blocking parents one after another stops at 5 a day. Left: a small school, where few parents fit |
| Open hundreds of pages in a day | Medium | 200 a day, and the admin is emailed |
| Guess a sign-in code, with no limit on tries of the site's own | High | 10 tries in 15 minutes for each address. The link still works |
| Tell from how long Log in took whether an email is a member's | Medium | The answer goes out before the work is done |
| Claim every school, to open pages kept for each | Medium | 5 schools, and 3 new ones in a month |
| Invite a parent before she joins, and so be someone she "knows" | Medium | Only her own invitation, contacts or saying so counts |
| Write something cruel on a student's page that their parent could not remove | Medium | The parent removes it, and its writer cannot post there again |
| Put a student's phone number, email or last name on their page | Medium | Refused |
| Have the site email a link of the attacker's, by using it as a name | Medium | Links are taken out of names |
| Add someone as a second parent, so that she signs in to the attacker's account | Medium | She is told whose account it is and can say it is not her family |
| Reach the live database through old deployments, which Pages never takes down | Medium | New ones refuse. `npm run live prune` deletes the old |
| Be accepted for two sits by two answers at one moment | Low | One waits for the other |
| Put a student's first name and grade with a parent's full name and every school | High | A student who is held back has no name, and nothing leads from a parent's name to one, until the families have something to do with each other. Members see only schools they share |
| Read a family's house info, address and phone after they block you, on the day of a sit | Medium | A block closes them at once |
| Work out a last name that is held back from the order of a list | Medium | Lists are in the order of what is shown |
| Learn who a waiting parent is by typing their email on a link of your own | Medium | Only opening the link signed in counts |
| Read house info with an address mistyped for a second parent | Low | It opens nothing until they say it is them |
| Send a parent your own sign-in link, so they write in your account | Low | The page says whose account it is |
| Fill the admin's inbox from the contact page | Low | Turnstile, 5 questions a day for an address and 200 in all |
| Keep a parent's phone number for good after one sit | Low | 30 days |
| Read a family's address and kids as a second parent added by a wrong address | Medium | They are told whose family it is, and nothing else until they agree |
| Learn a held back student's hours, and when they are out, from 98 searches | Medium | Such a search lists them whether they are free or not |
| Pass a daily limit with many tries at one moment | Medium | Each waits its turn |
| Write to parents under the site's own name | Medium | Such names are refused, with accents and look-alike letters too |
| Come back by a student's link after being turned away, blocked or removed | Medium | The family's links end with them |
| Put a link in an email's subject by hiding it in a name | Medium | Taken apart after the signs that hide it are gone |
| Ask after one address after another to learn who is a member | Low | Each ask counts |
| Guess the names of a family's kids, for good after one booking, from whether the referral form said a name was in it | Medium | The form goes by how the words are written and never looks at saved names |
| Read the words and name of a parent who blocked you, in a referral they wrote for someone else | Low | Left out |

## Tried, and held

* HTML in every text field, on 266 pages as five kinds of member and a stranger.
* Sixteen kinds of broken value in every field of every action.
* Continue with Google: an answer meant for another site, another browser or another try, one used twice, one that has
  run out, an address Google cannot speak for, and a link to somewhere else.
* Every action as a stranger, and every action on another family's things.
* A request sent from another website.
* Supabase's public key, against every table and function, with the grants
  Supabase gives by default.
* Known faults in the packages used: none.
* House info in emails, logs, calendar files and Admin: it is in none.
* Another family's booking, conversation or house info, by any id.
* Two parents at one moment, on a real Postgres.

## What code cannot fix

* **Three things Evan chose to keep**, on 2026-12-29. Blocking a parent hides their
  student, which can tell whose student it was, for up to 5 parents a day. Unpausing a
  page brings its old link back. A block goes when either account is deleted.
* **Messages, house info and addresses are not encrypted by column.** Supabase encrypts
  the whole database at rest, and whoever can open its dashboard can read them.
* **Nobody is checked.** An adult can lie about who they are, and a school
  is a member's own word. Joining is by invitation, by a student's or school's link, or by being let in
  from the waitlist, and none of these checks who someone is. What stands between a new member and a student's name is a
  connection: a parent who says they know them, the student's link, or a booking accepted. The names and schools of the people who join are worth reading.
* **A school's link goes as far as people pass it on.** It lets in up to 300 people a day, each new here with no
  connection to anyone. Replace it or turn it off under Schools.
* **A member's email is their key.** Whoever is in it is in the account.
* **The admin's most of all.** It opens everything. So do the Supabase,
  Cloudflare and GitHub accounts, and the Google one that has the sign-in client. Turn on two-step sign-in for all,
  and for the Gmail account that sends.
* **People take screenshots,** and a wifi password shared is shared. A guest
  network is the safer one to give.

## When something goes wrong

1. Suspend the account in Admin. It works at once.
2. On their page in Admin, look at who invited them and at Invitations, for who they brought in.
3. If a key may be out, make a new one in Supabase, run `npm run live keys`
   and `npm run live deploy`, then delete the old one.
4. New York and most states have a law on telling people whose private
   information was taken. Ask a lawyer the same day.
