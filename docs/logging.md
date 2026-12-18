# Salesforce Logging Guide

How to log in Apex, Flow and LWC so that the evidence already exists when something breaks in an org.

Read the guide once from start to finish. After that, use the checklist at the end during code review. The structure follows the seven principles in Vinod Pal's "How 7 Simple Logging Principles Made Me a Better Senior Developer" (Medium), applied to Salesforce. The Nebula Logger details were checked against its source on GitHub (`main` branch) on 2026-10-23.

## The short version

1. **Don't rely on `System.debug()`.** Use Nebula Logger. Its log events are published immediately, so they survive a rollback.
2. **Write for someone without the code.** Each entry says what happened, to which record and why.
3. **Log decisions, not just failures.** That includes fallbacks, partial saves, retries, skipped work and Flow fault paths.
4. **Link the transactions.** Pass the parent transaction ID through every async hop.
5. **Use four levels, each with a fixed meaning.** Expected failures aren't ERRORs.
6. **Log each failure once,** at the boundary that handles it.
7. **Log Ids, not records.** Keep record dumps, request bodies and tokens out of logs.
8. **Write one summary entry per important unit of work,** whether it succeeds or fails.

---

## 1. Why `System.debug()` isn't enough

- It only captures output if a trace flag was active *before* the failure. Debug logs have a size cap, get truncated when they go over it, and are deleted automatically. When a user reports a problem, the transaction that failed is usually gone.
- Its arguments are evaluated whether or not anyone is capturing the output. `System.debug(JSON.serialize(records))` spends CPU time on every run, in production, for nothing.
- If you write your own log records to make logs persistent, an unhandled exception rolls back the insert along with everything else. You lose the logs from exactly the transactions you need them from.

The fix is to publish log entries as a platform event set to **Publish Immediately**. An event like that goes out even if the transaction rolls back, and a subscriber turns it into records. Nebula Logger does this for us.

## 2. Setup: Nebula Logger

[Nebula Logger](https://github.com/jongpie/NebulaLogger) is open source and comes as an unlocked package or a managed package. The managed package adds the `Nebula` namespace (`Nebula.Logger.info(...)`). The examples in this guide assume the unlocked package.

What it gives us (verified in the source):

| Piece | What it does |
|---|---|
| `LogEntryEvent__e` | High-volume platform event with **Publish Immediately** behavior. Entries are held in memory until `Logger.saveLog()`, which publishes them (the default save method is `EVENT_BUS`). |
| `Log__c`, `LogEntry__c` | One `Log__c` per transaction and one `LogEntry__c` per entry. |
| `LoggerSettings__c` | Hierarchy custom setting (org, profile, user). Key fields: `LoggingLevel__c`, `StartTime__c` / `EndTime__c` (time window), `IsDataMaskingEnabled__c` (default on), `IsRecordFieldStrippingEnabled__c` (default off), `DefaultNumberOfDaysToRetainLogs__c` (default 14), `DefaultLogShareAccessLevel__c`. |
| `LogBatchPurger`, `LogBatchPurgeScheduler` | Delete logs past their retention date. |
| `LogEntryDataMaskRule__mdt` | Regex masking rules. It ships with rules for Visa, Mastercard and Amex card numbers and for SSNs. |
| Flow actions | Add Log Entry, Add Log Entry for an SObject Record, Add Log Entry for an SObject Record Collection, Save Log. |
| LWC | `import { getLogger } from 'c/logger'`. |
| Permission sets | `LoggerAdmin`, `LoggerLogViewer`, `LoggerEndUser`, `LoggerLogCreator`, and others. |

**First-day settings for a new org:**

1. Set the org-default `LoggingLevel__c` to `INFO`. **The shipped default is `FINEST`, which saves everything.**
2. Leave `IsDataMaskingEnabled__c` on.
3. Set `DefaultNumberOfDaysToRetainLogs__c` deliberately, and schedule `LogBatchPurgeScheduler`.
4. Assign the permission sets deliberately: `LoggerAdmin` for us, and `LoggerLogViewer` for whoever does support. Logs contain record data, so treat access to them like access to that data.

**When we can't install a package,** build the minimum version of the same design. You need a `Log__e` event with Publish Immediately, a trigger on it that inserts `Log__c`, and a small `Log` class that buffers entries and publishes them once in `save()`. Never insert log records directly from the code being logged.

## 3. Writing an entry

Use the pattern **what happened: why**, plus the record and a tag.

```apex
// Useless to anyone who isn't looking at the code
System.debug('Error in QuoteService');

// Actionable
Logger.warn('Discount approval skipped: requested 22% exceeds rep limit 15% (rule Discount_Tier_2)', opp.Id)
    .addTag('discount-approval');
```

- **The record:** Pass an Id (`Logger.warn(message, recordId)` or `.setRecord(recordId)`). It's stored in `RecordId__c`, so the reader is one click from the record, and you can search the logs for a given record.
- **Tags:** Use one tag per feature or integration (`checkout`, `fx-rates`, `quote-pdf`). Tags are how you filter later.
- **Test:** Could the newest admin act on this entry without opening the Developer Console? If not, rewrite it.

## 4. Levels

| Level | Meaning | Salesforce examples | What happens |
|---|---|---|---|
| **ERROR** | The operation failed and a person needs to look. | Exception caught at a boundary; callout failed with no fallback; batch chunk failed. | Alert |
| **WARN** | Something unusual happened, and the code coped. | Served cached data; partial DML; retry succeeded; work skipped unexpectedly. | Review weekly |
| **INFO** | A business event or a summary. | Integration run finished; summary entries (section 9). | Reports |
| **DEBUG** | Detail for troubleshooting. | Intermediate values, branch details. | Off unless switched on |

We don't use FINE, FINER or FINEST.

**These are not ERRORs:** validation-rule and duplicate-rule failures, bad user input, a record locked by another user that a retry handled, or a single failed login. They're the org working as designed. If they're logged as ERROR, the alert channel fills up, someone mutes it, and the next real failure goes unread.

**Alert on symptoms users feel,** like failed `AsyncApexJob` rows, a spike in ERROR entries per hour, or a rising callout failure rate. Org limit consumption (`OrgLimits.getMap()`) belongs on a dashboard you check during investigations.

**Switching on DEBUG for one user, for a limited time:** create a user-level `LoggerSettings__c` record with `LoggingLevel__c = DEBUG` and set `StartTime__c` / `EndTime__c` to cover the investigation. Everyone else stays at INFO. Afterward, the record stops applying on its own.

**Expensive messages:** a log call's arguments are built even when the level is off. Guard anything costly:

```apex
if (Logger.isDebugEnabled()) {
    Logger.debug('Pricing inputs: ' + JSON.serialize(summarizeInputs(lines)));
}
```

## 5. Log each failure once

Logging the same exception at every layer is the most common source of noise. One failed insert turns into three ERROR entries and three stack traces, and nobody can tell how many orders actually failed.

**Lower layers wrap the exception and rethrow it, without logging:**

```apex
try {
    insert order;
} catch (DmlException e) {
    throw new OrderException('Inserting order for cart ' + cartId, e); // the cause is kept
}
```

**The boundary logs once and translates the exception.** Boundaries are `@AuraEnabled` methods, invocable actions, REST resources, a Queueable's `execute`, and batch `execute`:

```apex
@AuraEnabled
public static Id submitOrder(Id cartId) {
    try {
        return OrderService.submit(cartId);
    } catch (Exception e) {
        Logger.error('Order submission failed', cartId, e).addTag('checkout');
        Logger.saveLog();
        throw new AuraHandledException('We couldn\'t submit your order. Support has the details.');
    }
}
```

**Watch out for `Logger.exception(...)`.** It logs at ERROR, saves, and then **rethrows the same exception**. That's handy in one place, but it's exactly the log-and-rethrow pattern, so if it runs at two layers you get duplicates. Use it at most once per call chain, and never below a boundary that also logs.

Lower layers can still log their *own* events, such as a WARN for a fallback they took. The rule is just that nobody logs the same exception twice.

## 6. Patterns by context

### Triggers

- Don't log per record. Aggregate, and write one entry per chunk.
- Call `Logger.saveLog()` once at the end of the handler. Each save is a publish, so don't save after every entry.

```apex
public void afterUpdate(List<Opportunity> newList, Map<Id, Opportunity> oldMap) {
    Integer skipped = 0;
    for (Opportunity opp : newList) {
        if (!CommissionPlans.hasPlan(opp.OwnerId)) {
            skipped++;
            continue;
        }
        // ...
    }
    if (skipped > 0) {
        Logger.warn('Commission recalculation skipped for ' + skipped + ' of ' + newList.size()
            + ' opportunities: owner has no commission plan').addTag('commissions');
    }
    Logger.saveLog();
}
```

### Partial-success DML

`Database.update(records, false)` never throws on row-level failures. The failures come back in the results array, and if nobody reads it, they vanish:

```apex
Database.SaveResult[] results = Database.update(contacts, false);
Integer failed = 0;
Set<String> statusCodes = new Set<String>();
for (Database.SaveResult r : results) {
    if (!r.isSuccess()) {
        failed++;
        statusCodes.add(String.valueOf(r.getErrors()[0].getStatusCode()));
    }
}
if (failed > 0) {
    Logger.warn('Contact sync saved ' + (contacts.size() - failed) + ' of ' + contacts.size()
        + ' rows; status codes: ' + String.join(new List<String>(statusCodes), ', ')).addTag('contact-sync');
}
```

### Callouts

Log fallbacks, because the user sees stale data and nothing looks wrong:

```apex
HttpRequest req = FxClient.buildRatesRequest(); // GET to callout:FX_Rates, no body
try {
    rates = FxClient.parse(new Http().send(req));
} catch (CalloutException e) {
    rates = (Map<String, Decimal>) Cache.Org.get('local.FxRates.latest');
    Logger.warn('FX callout failed, serving cached rates from ' + Cache.Org.get('local.FxRates.fetchedAt'), e)
        .setHttpRequestDetails(req, new List<String>{ 'Accept' })
        .addTag('fx-rates');
}
```

- A non-2xx status code is a branch too. Log it as WARN if you coped, or ERROR if you didn't.
- `setHttpRequestDetails(request, headersToLog)`: the header list is an **allow-list**. Never include `Authorization`, cookies or API-key headers.
- `setHttpRequestDetails` **always logs the request body** (masked and truncated), and `setHttpResponseDetails` logs the response body. Don't use either on token endpoints or on payloads that carry personal data. In those cases, log the endpoint, the status and your own one-line description.
- Use retries carefully. Don't log each attempt. Log the outcome once, like "succeeded on attempt 2" or "gave up after 3".

### Queueables, with a Transaction Finalizer

The Queueable links itself to the transaction that enqueued it, and a finalizer records the outcome. The finalizer runs after the job ends, even when the job dies of an uncaught exception. That matters because entries buffered in a job that crashes are never saved.

```apex
public class GenerateQuotePdf implements Queueable, Database.AllowsCallouts {
    private final Id quoteId;
    private final String parentTransactionId = Logger.getTransactionId(); // captured when enqueued

    public GenerateQuotePdf(Id quoteId) {
        this.quoteId = quoteId;
    }

    public void execute(QueueableContext ctx) {
        Logger.setParentLogTransactionId(parentTransactionId);
        Logger.setAsyncContext(ctx);
        System.attachFinalizer(new QuotePdfFinalizer(quoteId, parentTransactionId));
        // ... the work
        Logger.saveLog();
    }
}

public class QuotePdfFinalizer implements Finalizer {
    private final Id quoteId;
    private final String parentTransactionId;

    public QuotePdfFinalizer(Id quoteId, String parentTransactionId) {
        this.quoteId = quoteId;
        this.parentTransactionId = parentTransactionId;
    }

    public void execute(FinalizerContext ctx) {
        Logger.setParentLogTransactionId(parentTransactionId);
        Logger.setAsyncContext(ctx);
        if (ctx.getResult() == ParentJobResult.UNHANDLED_EXCEPTION) {
            Logger.error('Quote PDF job failed', quoteId, ctx.getException()).addTag('quote-pdf');
        } else {
            Logger.info('Quote PDF job finished', quoteId).addTag('quote-pdf');
        }
        Logger.saveLog();
    }
}
```

### Batch Apex

```apex
public class ContactSyncBatch implements Database.Batchable<SObject> {
    private final String parentTransactionId = Logger.getTransactionId();

    public Database.QueryLocator start(Database.BatchableContext ctx) {
        Logger.setParentLogTransactionId(parentTransactionId);
        Logger.setAsyncContext(ctx);
        Logger.saveLog();
        return Database.getQueryLocator([SELECT Id, Email FROM Contact WHERE Sync__c = true]);
    }

    public void execute(Database.BatchableContext ctx, List<Contact> scope) {
        Logger.setParentLogTransactionId(parentTransactionId);
        Logger.setAsyncContext(ctx);
        // ... work; aggregate this chunk's failures into one entry
        Logger.saveLog();
    }

    public void finish(Database.BatchableContext ctx) {
        AsyncApexJob job = [
            SELECT JobItemsProcessed, TotalJobItems, NumberOfErrors
            FROM AsyncApexJob WHERE Id = :ctx.getJobId()
        ];
        Logger.setParentLogTransactionId(parentTransactionId);
        Logger.info('Contact sync finished: ' + job.JobItemsProcessed + ' of ' + job.TotalJobItems
            + ' chunks processed, ' + job.NumberOfErrors + ' failed').addTag('contact-sync');
        Logger.saveLog();
    }
}
```

If the same error hits 500 chunks, report it as one line with a count in `finish()`, not as 500 entries.

### Flow

- **Every fault connector goes somewhere.** A fault path that leads nowhere turns a failure into an email in someone's inbox. Route each one to **Add Log Entry**, with a message containing the flow name, the element that failed and `{!$Flow.FaultMessage}`, plus the record Id. Then call **Save Log**.
- Record-triggered flows need this too. Nobody watches them run.
- If a Decision element skips work in a case you didn't expect to happen often, give that branch a WARN entry.
- Use **Add Log Entry** with the record Id. Avoid the "for an SObject Record" and "Record Collection" actions, because they serialize whole records (see section 8).

### LWC

Log **client-side** failures only. If the error came from one of our Apex methods, the Apex boundary already logged it, and logging it again here creates a duplicate.

```js
import { LightningElement, api, wire } from 'lwc';
import { getRecord } from 'lightning/uiRecordApi';
import { getLogger } from 'c/logger';
import AMOUNT from '@salesforce/schema/Opportunity.Amount';

export default class QuotePanel extends LightningElement {
    @api recordId;
    logger = getLogger();

    @wire(getRecord, { recordId: '$recordId', fields: [AMOUNT] })
    wiredOpportunity({ error }) {
        if (error) {
            this.logger.warn('Quote panel could not load the opportunity')
                .setRecordId(this.recordId)
                .setExceptionDetails(error)
                .addTag('quote-panel');
            this.logger.saveLog();
        }
    }
}
```

Every `saveLog()` from LWC is a server call. Never log from a render loop or from `renderedCallback()` without a guard.

## 7. Linking transactions

One click can produce several transactions. A rep saves an opportunity, a trigger enqueues a Queueable, the Queueable calls a document service, the service publishes an event back, and a subscriber attaches the PDF. Each step runs as its own transaction with its own log.

- **Async Apex:** capture `Logger.getTransactionId()` when you enqueue, and call `Logger.setParentLogTransactionId(...)` at the start of every async step (see the examples above). Nebula links the child `Log__c` records to the parent through `ParentLog__c`.
- **Platform events you publish:** add a `ParentTransactionId__c` field to the payload, and set the parent in the subscriber.
- **Outbound callouts:** send the transaction ID as a header (`X-Correlation-Id`, or `traceparent` if the other side uses OpenTelemetry). Then their logs and ours share an ID.
- **Inbound Apex REST:** read the caller's correlation header from `RestContext.request.headers` and include it in your entries.

**Cardinality.** A field with many possible values, like a record Id or a user Id, is what lets you find one customer's problem. In `LogEntry__c`, those fields only cost storage. Reports should group by low-cardinality fields like level, tag and status code. If logs are forwarded to an external monitoring tool, keep record Ids out of metric tags. Each distinct value becomes its own time series there, and the bill grows with them.

## 8. Secrets and personal data

Logs travel further than the data they describe. More people can read them, and full and partial copy sandboxes carry `Log__c` / `LogEntry__c` into environments where contractors and test users work.

**Rules:**

- **Log Ids, not SObjects.** The overloads that take an `SObject` or a list of them (`setRecord(record)`, the logging methods with a record parameter, and the Flow actions for records and collections) store the record's **full JSON** in `RecordJson__c`. That can include an SSN, a birthdate or bank details. Field stripping (`IsRecordFieldStrippingEnabled__c`, off by default) only removes fields the *running user* can't see, and that's rarely the protection you need.
- **Masking is a backstop, not a plan.** `LogEntryDataMaskRule__mdt` uses regexes for well-known formats. It can't recognize an account number in a custom format, a diagnosis or a home address. Add rules for formats we handle, but design so that the data never reaches the logger at all.
- **HTTP details:** follow the callout rules in section 6. Allow-list the headers, and keep bodies from auth endpoints and personal-data payloads out of logs. `setRestRequestDetails(RestContext.request)` logs the inbound body, so the same caution applies.
- **Shield Platform Encryption:** Apex sees encrypted fields decrypted. Logging them copies plaintext into a field that isn't encrypted.
- **Access:** keep log sharing private (`DefaultLogShareAccessLevel__c`), and grant read access through Nebula's permission sets.
- **Sandboxes:** consider purging logs in the org's `SandboxPostCopy` class after a refresh.
- **Combinations identify people.** An Account Id, a ZIP code and two appointment dates can point to one person, even though no single field looks sensitive.

To follow a session or token through the logs without storing it, log a keyed hash:

```apex
Blob mac = Crypto.generateMac('hmacSHA256', Blob.valueOf(sessionToken), logHashKey);
String sessionRef = EncodingUtil.convertToHex(mac).left(16);
```

Keep the key somewhere log readers can't see it. Anyone can reverse a plain hash of a guessable value by hashing candidates, and the key stops that.

**Prove it with a test.** Use a fake token that no mask rule matches as the real tripwire. The shipped rules would mask a test card number, so a card-number check only proves the backstop works, not that your code is clean.

```apex
@IsTest
static void paymentLogsNeverContainCardNumbersOrTokens() {
    final String fakeCard = '4111111111111111';
    final String fakeToken = 'test-token-do-not-log';
    Test.setMock(HttpCalloutMock.class, new PaymentGatewayMock());

    Test.startTest();
    PaymentService.charge(new PaymentRequest(fakeCard, fakeToken, 25.00));
    Test.stopTest(); // delivers LogEntryEvent__e, which creates Log__c and LogEntry__c

    List<LogEntry__c> entries = [
        SELECT Message__c, RecordJson__c, HttpRequestBody__c, HttpRequestHeaders__c,
               HttpResponseBody__c, ExceptionMessage__c
        FROM LogEntry__c
    ];
    Assert.isFalse(entries.isEmpty(), 'Expected the charge to log something; check LoggerSettings__c for the test user');
    for (LogEntry__c entry : entries) {
        String row = JSON.serialize(entry);
        Assert.isFalse(row.contains(fakeToken), 'Token reached a log entry');
        Assert.isFalse(row.contains(fakeCard), 'Card number reached a log entry unmasked');
    }
}
```

## 9. Summary entries: one per unit of work

Some questions need the whole request in one place. Say a product owner asks whether reps in one region have waited longer for quotes since the new pricing engine was switched on for them. Scattered entries can't answer that without new code and a deploy. A summary entry answers it with a report.

At the end of an important operation, write **one** INFO entry that describes all of it. It must fire on failure too, with the status. Nebula supports custom fields for this: add them to `LogEntryEvent__e` and `LogEntry__c`, map them in `LoggerFieldMapping__mdt`, and set them with `setField`:

```apex
public static QuoteResult generateQuote(Id opportunityId) {
    Long started = System.currentTimeMillis();
    String status = 'failed';
    try {
        QuoteResult result = QuoteService.generate(opportunityId);
        status = 'success';
        return result;
    } finally {
        Logger.info('quote_generated: ' + status, opportunityId)
            .addTag('summary')
            .setField(new Map<Schema.SObjectField, Object>{
                LogEntryEvent__e.Operation__c        => 'quote_generated',
                LogEntryEvent__e.Status__c           => status,
                LogEntryEvent__e.NewPricingEngine__c => FeatureManagement.checkPermission('New_Pricing_Engine'),
                LogEntryEvent__e.DurationMs__c       => System.currentTimeMillis() - started,
                LogEntryEvent__e.SoqlQueries__c      => Limits.getQueries(),
                LogEntryEvent__e.CpuMs__c            => Limits.getCpuTime()
            });
        Logger.saveLog(); // publish-immediately, so it survives the rollback from a rethrow
    }
}
```

- `FeatureManagement.checkPermission` checks a custom permission for the running user, which makes it a cheap feature flag to record.
- The `Limits` class gives you SOQL, DML and CPU usage for free.
- **Read the result as a lead, not a verdict.** If reps on the new engine also build quotes with twice as many line items, the engine may not be the cause. Record the fields you'd need to rule that out, like `LineItems__c`.
- A `LimitException` can't be caught, and when one is thrown, `finally` doesn't run. For Queueables, put the summary in the Transaction Finalizer instead. For batch jobs, put it in `finish()`.
- A summary holds a user and a record, so section 8 applies in full. Decide its fields up front, and limit who can report on them.

Don't add summaries everywhere. Start with the integration or entry point that generates the most support cases, and add fields when new questions come up.

## Review checklist

Use this list when reviewing Apex, Flow or LWC changes:

1. **Readable cold.** Each entry gives the outcome, the reason and the record Id, so it makes sense without the code.
2. **Earns its place.** Each new log call has a reader and a use. There's no logging per record in loops, no leftover `System.debug`, expensive messages are guarded with `isDebugEnabled()`, and `saveLog()` is called once per unit of work.
3. **No silent branches.** Every `catch`, partial-success DML call, callout fallback, non-2xx response, retry and Flow fault path leaves an entry.
4. **Linked.** Async steps call `setParentLogTransactionId` and `setAsyncContext`, and events and callouts carry the correlation ID.
5. **Honest levels.** Levels follow section 4. Validation, duplicate-rule and user-input failures aren't ERRORs.
6. **Logged once.** Lower layers wrap with a cause and rethrow, the boundary logs and translates, and `Logger.exception` appears at most once per call chain.
7. **No sensitive data.** Entries use Ids, not SObjects. Bodies from auth or PII calls stay out, HTTP headers are allow-listed, and the leak test covers new payment or PII paths.
8. **Summarized.** Key operations write one summary entry, on failure as well as success, from a `finally` block, a finalizer or `finish()`.

## Further reading

- Nebula Logger: <https://github.com/jongpie/NebulaLogger>, and its wiki for setup, Flow and LWC usage
- OWASP Logging Cheat Sheet: <https://cheatsheetseries.owasp.org/cheatsheets/Logging_Cheat_Sheet.html>
- Apex Developer Guide, Transaction Finalizers: <https://developer.salesforce.com/docs/atlas.en-us.apexcode.meta/apexcode/apex_transaction_finalizers.htm>
- Vinod Pal, "How 7 Simple Logging Principles Made Me a Better Senior Developer": <https://medium.com/@vndpal/how-7-simple-logging-principles-made-me-a-better-senior-developer-246a627e2546>
