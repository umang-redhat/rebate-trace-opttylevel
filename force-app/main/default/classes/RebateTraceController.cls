/**
 * Builds a read-only trace from Rebate Program Member through payout objects to
 * Transaction Journal and related Opportunity (first comma-separated token in
 * TransactionJournal.Associated_Opportunities__c matches Opportunity.Opportunity_Number__c).
 */
public with sharing class RebateTraceController {
    private static final String RMPA_FIELD_REBATE_ATTRIBUTES = 'Rebate_Attributes__c';
    private static final String REBATE_MEMBER_AGGREGATE_ITEM_OBJECT = 'RebateMemberAggregateItem';
    private static final String TJ_ASSOCIATED_OPPORTUNITIES = 'Associated_Opportunities__c';
    private static final String OPP_OPPORTUNITY_NUMBER = 'Opportunity_Number__c';

    @AuraEnabled(cacheable=true)
    public static List<RebateTraceTypes.TracePath> traceFromRebateProgramMember(Id rebateProgramMemberId) {
        return traceFromRebateProgramMemberInternal(rebateProgramMemberId, null);
    }

    /**
     * Same trace as {@link #traceFromRebateProgramMember}, but only member payouts for the given payout period
     * are included (for program-period workbench filters).
     */
    @AuraEnabled(cacheable=true)
    public static List<RebateTraceTypes.TracePath> traceFromRebateProgramMemberForPeriod(
        Id rebateProgramMemberId,
        Id rebateProgramPayoutPeriodId
    ) {
        if (rebateProgramPayoutPeriodId == null) {
            throw new AuraHandledException(Label.RebateTrace_Error_PeriodRequired);
        }
        return traceFromRebateProgramMemberInternal(rebateProgramMemberId, rebateProgramPayoutPeriodId);
    }

    private static List<RebateTraceTypes.TracePath> traceFromRebateProgramMemberInternal(
        Id rebateProgramMemberId,
        Id rebateProgramPayoutPeriodId
    ) {
        if (rebateProgramMemberId == null) {
            throw new AuraHandledException(Label.RebateTrace_Error_MemberRequired);
        }

        TraceSchemaCache schema = createTraceSchemaCache();
        if (!isIdWithPrefix(rebateProgramMemberId, schema.memberKeyPrefix)) {
            throw new AuraHandledException(Label.RebateTrace_Error_InvalidMember);
        }

        List<RebateProgramMember> members = [
            SELECT Id, Name
            FROM RebateProgramMember
            WHERE Id = :rebateProgramMemberId
            WITH USER_MODE
        ];
        if (members.isEmpty()) {
            return new List<RebateTraceTypes.TracePath>();
        }
        RebateProgramMember member = members[0];

        List<RebateProgramMemberPayout> memberPayouts;
        if (rebateProgramPayoutPeriodId == null) {
            memberPayouts = [
                SELECT Id, Name, MemberId
                FROM RebateProgramMemberPayout
                WHERE MemberId = :rebateProgramMemberId
                WITH USER_MODE
            ];
        } else {
            memberPayouts = [
                SELECT Id, Name, MemberId
                FROM RebateProgramMemberPayout
                WHERE MemberId = :rebateProgramMemberId AND PeriodId = :rebateProgramPayoutPeriodId
                WITH USER_MODE
            ];
        }
        if (memberPayouts.isEmpty()) {
            if (rebateProgramPayoutPeriodId == null) {
                return singleMemberOnlyPaths(member, schema);
            }
            return new List<RebateTraceTypes.TracePath>();
        }

        Map<Id, RebateProgramMemberPayout> payoutById = new Map<Id, RebateProgramMemberPayout>(memberPayouts);
        Set<Id> memberPayoutIds = payoutById.keySet();

        List<ProgramRebateTypePayout> typePayouts = [
            SELECT Id, Name, RebateProgramMemberPayoutId
            FROM ProgramRebateTypePayout
            WHERE RebateProgramMemberPayoutId IN :memberPayoutIds
            WITH USER_MODE
        ];
        if (typePayouts.isEmpty()) {
            return pathsThroughPayoutsOnly(member, memberPayouts, schema);
        }

        Map<Id, ProgramRebateTypePayout> typePayoutById = new Map<Id, ProgramRebateTypePayout>(typePayouts);
        Set<Id> typePayoutIds = typePayoutById.keySet();

        List<ProgramRebateTypPayoutSrc> sources = [
            SELECT Id, Name, ProgramRebateTypePayoutId, RebateAmount, AggregateIdentifierId
            FROM ProgramRebateTypPayoutSrc
            WHERE ProgramRebateTypePayoutId IN :typePayoutIds
            WITH USER_MODE
        ];
        if (sources.isEmpty()) {
            return pathsThroughTypePayouts(member, memberPayouts, typePayouts, schema);
        }

        Set<Id> aggregateIds = new Set<Id>();
        for (ProgramRebateTypPayoutSrc src : sources) {
            Id aggId = src.AggregateIdentifierId;
            if (aggId != null && isIdWithPrefix(aggId, schema.rmpaKeyPrefix)) {
                aggregateIds.add(aggId);
            }
        }

        Map<Id, RebateMemberProductAggregate> aggregateById = loadRebateMemberProductAggregates(aggregateIds);

        Set<Id> journalIds = new Set<Id>();
        for (RebateMemberProductAggregate agg : aggregateById.values()) {
            if (agg.TransactionJournalId != null) {
                journalIds.add(agg.TransactionJournalId);
            }
        }

        Map<Id, Id> fallbackTransactionJournalIdByAggregateId = new Map<Id, Id>();
        addJournalsFromRebateMemberAggregateItems(aggregateById, journalIds, fallbackTransactionJournalIdByAggregateId);

        Map<Id, TransactionJournal> journalById = loadTransactionJournals(journalIds);

        Map<Id, Id> opportunityIdByJournalId = new Map<Id, Id>();
        Map<Id, String> opportunityNameById = new Map<Id, String>();
        loadOpportunitiesByAssociatedOpportunityNumbers(journalById, opportunityIdByJournalId, opportunityNameById);

        return assembleFromPayoutSources(
            member,
            sources,
            payoutById,
            typePayoutById,
            aggregateById,
            journalById,
            opportunityIdByJournalId,
            opportunityNameById,
            fallbackTransactionJournalIdByAggregateId,
            schema
        );
    }

    @TestVisible
    private static List<RebateTraceTypes.TracePath> assembleFromPayoutSources(
        RebateProgramMember member,
        List<ProgramRebateTypPayoutSrc> sources,
        Map<Id, RebateProgramMemberPayout> payoutById,
        Map<Id, ProgramRebateTypePayout> typePayoutById,
        Map<Id, RebateMemberProductAggregate> aggregateById,
        Map<Id, TransactionJournal> journalById,
        Map<Id, Id> opportunityIdByJournalId,
        Map<Id, String> opportunityNameById
    ) {
        return assembleFromPayoutSources(
            member,
            sources,
            payoutById,
            typePayoutById,
            aggregateById,
            journalById,
            opportunityIdByJournalId,
            opportunityNameById,
            new Map<Id, Id>(),
            createTraceSchemaCache()
        );
    }

    /** Tests: assembly with optional fallback when RebateMemberProductAggregate.TransactionJournalId is null. */
    @TestVisible
    private static List<RebateTraceTypes.TracePath> assembleFromPayoutSourcesWithJournalFallback(
        RebateProgramMember member,
        List<ProgramRebateTypPayoutSrc> sources,
        Map<Id, RebateProgramMemberPayout> payoutById,
        Map<Id, ProgramRebateTypePayout> typePayoutById,
        Map<Id, RebateMemberProductAggregate> aggregateById,
        Map<Id, TransactionJournal> journalById,
        Map<Id, Id> opportunityIdByJournalId,
        Map<Id, String> opportunityNameById,
        Map<Id, Id> fallbackTransactionJournalIdByAggregateId
    ) {
        return assembleFromPayoutSources(
            member,
            sources,
            payoutById,
            typePayoutById,
            aggregateById,
            journalById,
            opportunityIdByJournalId,
            opportunityNameById,
            fallbackTransactionJournalIdByAggregateId == null ? new Map<Id, Id>() : fallbackTransactionJournalIdByAggregateId,
            createTraceSchemaCache()
        );
    }

    private static List<RebateTraceTypes.TracePath> assembleFromPayoutSources(
        RebateProgramMember member,
        List<ProgramRebateTypPayoutSrc> sources,
        Map<Id, RebateProgramMemberPayout> payoutById,
        Map<Id, ProgramRebateTypePayout> typePayoutById,
        Map<Id, RebateMemberProductAggregate> aggregateById,
        Map<Id, TransactionJournal> journalById,
        Map<Id, Id> opportunityIdByJournalId,
        Map<Id, String> opportunityNameById,
        Map<Id, Id> fallbackTransactionJournalIdByAggregateId,
        TraceSchemaCache schema
    ) {
        List<RebateTraceTypes.TracePath> paths = new List<RebateTraceTypes.TracePath>();
        Integer pathIndex = 0;
        for (ProgramRebateTypPayoutSrc src : sources) {
            pathIndex++;
            ProgramRebateTypePayout typePayout = typePayoutById.get(src.ProgramRebateTypePayoutId);
            if (typePayout == null) {
                continue;
            }
            RebateProgramMemberPayout memberPayout = payoutById.get(typePayout.RebateProgramMemberPayoutId);
            if (memberPayout == null) {
                continue;
            }

            RebateTraceTypes.TracePath path = new RebateTraceTypes.TracePath();
            path.pathIndex = pathIndex;
            path.calculatedRebateAmount = src.RebateAmount;
            path.payoutSourceId = src.Id;
            List<RebateTraceTypes.TraceStep> steps = new List<RebateTraceTypes.TraceStep>();
            path.steps = steps;

            steps.add(
                step(1, schema.labelRebateProgramMember, 'RebateProgramMember', member.Id, member.Name, null)
            );
            steps.add(
                step(
                    2,
                    schema.labelRebateProgramMemberPayout,
                    'RebateProgramMemberPayout',
                    memberPayout.Id,
                    memberPayout.Name,
                    null
                )
            );
            steps.add(
                step(
                    3,
                    schema.labelProgramRebateTypePayout,
                    'ProgramRebateTypePayout',
                    typePayout.Id,
                    typePayout.Name,
                    null
                )
            );
            steps.add(
                step(
                    4,
                    schema.labelProgramRebateTypPayoutSrc,
                    'ProgramRebateTypPayoutSrc',
                    src.Id,
                    src.Name,
                    src.RebateAmount
                )
            );

            Id aggIdentifier = src.AggregateIdentifierId;
            RebateMemberProductAggregate aggregate = null;
            if (aggIdentifier != null && isIdWithPrefix(aggIdentifier, schema.rmpaKeyPrefix)) {
                aggregate = aggregateById.get(aggIdentifier);
            }

            if (aggregate != null) {
                path.rebateAggregateAttributes = readRebateAggregateAttributes(aggregate);
                steps.add(
                    step(
                        5,
                        schema.labelRebateMemberProductAggregate,
                        'RebateMemberProductAggregate',
                        aggregate.Id,
                        aggregate.Name,
                        null
                    )
                );
                Id journalId = aggregate.TransactionJournalId;
                if (journalId == null && fallbackTransactionJournalIdByAggregateId != null) {
                    journalId = fallbackTransactionJournalIdByAggregateId.get(aggregate.Id);
                }
                TransactionJournal journal = journalId != null ? journalById.get(journalId) : null;
                if (journal != null) {
                    steps.add(
                        step(
                            6,
                            schema.labelTransactionJournal,
                            'TransactionJournal',
                            journal.Id,
                            journal.Name,
                            null
                        )
                    );
                    Id oppId = opportunityIdByJournalId.get(journal.Id);
                    if (oppId != null) {
                        path.opportunityId = oppId;
                        path.opportunityName = opportunityNameById.get(oppId);
                    }
                }
            } else if (aggIdentifier != null) {
                steps.add(
                    step(
                        5,
                        schema.labelOtherAggregate,
                        'AggregateIdentifier',
                        aggIdentifier,
                        String.valueOf(aggIdentifier),
                        null
                    )
                );
            }

            paths.add(path);
        }
        return paths;
    }

    /**
     * When RebateMemberProductAggregate.TransactionJournalId is null, the aggregate is often still linked to
     * one or more journals through RebateMemberAggregateItem (one item per qualifying transaction journal).
     */
    private static void addJournalsFromRebateMemberAggregateItems(
        Map<Id, RebateMemberProductAggregate> aggregateById,
        Set<Id> journalIds,
        Map<Id, Id> fallbackTransactionJournalIdByAggregateId
    ) {
        fallbackTransactionJournalIdByAggregateId.clear();
        if (aggregateById == null || aggregateById.isEmpty()) {
            return;
        }

        String itemObjectKey = REBATE_MEMBER_AGGREGATE_ITEM_OBJECT.toLowerCase();
        if (!Schema.getGlobalDescribe().containsKey(itemObjectKey)) {
            return;
        }
        Schema.DescribeSObjectResult itemDescribe = Schema.getGlobalDescribe().get(itemObjectKey).getDescribe();
        if (!itemDescribe.isAccessible()) {
            return;
        }

        String parentField = resolveReferenceFieldApiName(
            itemDescribe,
            RebateMemberProductAggregate.SObjectType,
            new List<String>{ 'rebatememberproductaggregateid', 'memberproductaggregateid' }
        );
        String tjField = resolveReferenceFieldApiName(
            itemDescribe,
            TransactionJournal.SObjectType,
            new List<String>{ 'transactionjournalid' }
        );
        if (String.isBlank(parentField) || String.isBlank(tjField)) {
            return;
        }

        Set<Id> aggregateIdsNeedingItems = new Set<Id>();
        for (RebateMemberProductAggregate agg : aggregateById.values()) {
            if (agg.TransactionJournalId == null) {
                aggregateIdsNeedingItems.add(agg.Id);
            }
        }
        if (aggregateIdsNeedingItems.isEmpty()) {
            return;
        }

        String soql =
            'SELECT ' +
            parentField +
            ', ' +
            tjField +
            ' FROM ' +
            REBATE_MEMBER_AGGREGATE_ITEM_OBJECT +
            ' WHERE ' +
            parentField +
            ' IN :aggregateIdsNeedingItems AND ' +
            tjField +
            ' != NULL';

        Map<Id, Set<Id>> journalIdsByAggregateId = new Map<Id, Set<Id>>();
        try {
            for (
                SObject row : Database.queryWithBinds(
                    soql,
                    new Map<String, Object>{ 'aggregateIdsNeedingItems' => aggregateIdsNeedingItems },
                    AccessLevel.USER_MODE
                )
            ) {
                Id aggId = (Id) row.get(parentField);
                Id tjId = (Id) row.get(tjField);
                if (aggId == null || tjId == null) {
                    continue;
                }
                if (!journalIdsByAggregateId.containsKey(aggId)) {
                    journalIdsByAggregateId.put(aggId, new Set<Id>());
                }
                journalIdsByAggregateId.get(aggId).add(tjId);
            }
        } catch (Exception e) {
            return;
        }

        for (Id aggId : aggregateIdsNeedingItems) {
            Set<Id> candidates = journalIdsByAggregateId.get(aggId);
            if (candidates == null || candidates.isEmpty()) {
                continue;
            }
            Id chosen = minIdLexicographic(candidates);
            fallbackTransactionJournalIdByAggregateId.put(aggId, chosen);
            journalIds.add(chosen);
        }
    }

    private static Id minIdLexicographic(Set<Id> ids) {
        Id minId = null;
        for (Id i : ids) {
            if (i == null) {
                continue;
            }
            if (minId == null || String.valueOf(i) < String.valueOf(minId)) {
                minId = i;
            }
        }
        return minId;
    }

    private static String resolveReferenceFieldApiName(
        Schema.DescribeSObjectResult objectDescribe,
        Schema.SObjectType targetType,
        List<String> preferredLowercaseFieldNames
    ) {
        Map<String, Schema.SObjectField> fieldMap = objectDescribe.fields.getMap();
        if (preferredLowercaseFieldNames != null) {
            for (String preferred : preferredLowercaseFieldNames) {
                if (!fieldMap.containsKey(preferred)) {
                    continue;
                }
                Schema.DescribeFieldResult fr = fieldMap.get(preferred).getDescribe();
                if (!fr.isAccessible() || fr.getType() != Schema.DisplayType.REFERENCE) {
                    continue;
                }
                for (Schema.SObjectType ref : fr.getReferenceTo()) {
                    if (ref == targetType) {
                        return fr.getName();
                    }
                }
            }
        }
        for (Schema.SObjectField tok : fieldMap.values()) {
            Schema.DescribeFieldResult fr = tok.getDescribe();
            if (!fr.isAccessible() || fr.getType() != Schema.DisplayType.REFERENCE) {
                continue;
            }
            for (Schema.SObjectType ref : fr.getReferenceTo()) {
                if (ref == targetType) {
                    return fr.getName();
                }
            }
        }
        return null;
    }

    private static Map<Id, TransactionJournal> loadTransactionJournals(Set<Id> journalIds) {
        Map<Id, TransactionJournal> result = new Map<Id, TransactionJournal>();
        if (journalIds.isEmpty()) {
            return result;
        }
        String fields = 'Id, Name';
        if (isFieldAccessible(TransactionJournal.SObjectType, TJ_ASSOCIATED_OPPORTUNITIES)) {
            fields += ', ' + TJ_ASSOCIATED_OPPORTUNITIES;
        }
        String soql = 'SELECT ' + fields + ' FROM TransactionJournal WHERE Id IN :journalIds';
        try {
            for (
                SObject row : Database.queryWithBinds(
                    soql,
                    new Map<String, Object>{ 'journalIds' => journalIds },
                    AccessLevel.USER_MODE
                )
            ) {
                result.put((Id) row.get('Id'), (TransactionJournal) row);
            }
        } catch (Exception e) {
            /* field or access differs */
        }
        return result;
    }

    /**
     * Resolves Opportunity using the first comma-separated opportunity number in
     * TransactionJournal.Associated_Opportunities__c (matched to Opportunity.Opportunity_Number__c).
     */
    private static void loadOpportunitiesByAssociatedOpportunityNumbers(
        Map<Id, TransactionJournal> journalById,
        Map<Id, Id> opportunityIdByJournalId,
        Map<Id, String> opportunityNameById
    ) {
        opportunityIdByJournalId.clear();
        if (
            journalById.isEmpty() ||
            !isFieldAccessible(TransactionJournal.SObjectType, TJ_ASSOCIATED_OPPORTUNITIES) ||
            !isFieldAccessible(Opportunity.SObjectType, OPP_OPPORTUNITY_NUMBER)
        ) {
            return;
        }

        Set<String> numbers = new Set<String>();
        Map<Id, String> numberByJournalId = new Map<Id, String>();
        for (TransactionJournal tj : journalById.values()) {
            String firstNumber = firstCommaSeparatedToken(tj.get(TJ_ASSOCIATED_OPPORTUNITIES));
            if (String.isBlank(firstNumber)) {
                continue;
            }
            numbers.add(firstNumber);
            numberByJournalId.put(tj.Id, firstNumber);
        }
        if (numbers.isEmpty()) {
            return;
        }

        Map<String, Id> opportunityIdByNumber = new Map<String, Id>();
        String oppSoql =
            'SELECT Id, Name, ' +
            OPP_OPPORTUNITY_NUMBER +
            ' FROM Opportunity WHERE ' +
            OPP_OPPORTUNITY_NUMBER +
            ' IN :numbers';
        try {
            for (
                SObject row : Database.queryWithBinds(
                    oppSoql,
                    new Map<String, Object>{ 'numbers' => numbers },
                    AccessLevel.USER_MODE
                )
            ) {
                Object numVal = row.get(OPP_OPPORTUNITY_NUMBER);
                if (numVal == null) {
                    continue;
                }
                String num = String.valueOf(numVal).trim();
                if (String.isBlank(num)) {
                    continue;
                }
                Id oppId = (Id) row.get('Id');
                if (!opportunityIdByNumber.containsKey(num)) {
                    opportunityIdByNumber.put(num, oppId);
                    opportunityNameById.put(oppId, (String) row.get('Name'));
                }
            }
        } catch (Exception e) {
            return;
        }

        for (Id journalId : numberByJournalId.keySet()) {
            Id resolved = opportunityIdByNumber.get(numberByJournalId.get(journalId));
            if (resolved != null) {
                opportunityIdByJournalId.put(journalId, resolved);
            }
        }
    }

    /** First non-blank segment after splitting on comma (e.g. multiple opportunity numbers on the journal). */
    @TestVisible
    private static String firstCommaSeparatedToken(Object rawVal) {
        if (rawVal == null) {
            return null;
        }
        String s = String.valueOf(rawVal).trim();
        if (String.isBlank(s)) {
            return null;
        }
        for (String part : s.split(',')) {
            String t = part.trim();
            if (!String.isBlank(t)) {
                return t;
            }
        }
        return null;
    }

    private static Boolean isFieldAccessible(Schema.SObjectType objectType, String fieldApiName) {
        if (objectType == null || String.isBlank(fieldApiName)) {
            return false;
        }
        Map<String, Schema.SObjectField> fieldMap = objectType.getDescribe().fields.getMap();
        String key = fieldApiName.toLowerCase();
        if (!fieldMap.containsKey(key)) {
            return false;
        }
        return fieldMap.get(key).getDescribe().isAccessible();
    }

    private static Map<Id, RebateMemberProductAggregate> loadRebateMemberProductAggregates(Set<Id> aggregateIds) {
        if (aggregateIds == null || aggregateIds.isEmpty()) {
            return new Map<Id, RebateMemberProductAggregate>();
        }
        List<String> fields = new List<String>{ 'Id', 'Name', 'TransactionJournalId' };
        if (isFieldAccessible(RebateMemberProductAggregate.SObjectType, RMPA_FIELD_REBATE_ATTRIBUTES)) {
            fields.add(RMPA_FIELD_REBATE_ATTRIBUTES);
        }
        String soql =
            'SELECT ' +
            String.join(fields, ', ') +
            ' FROM RebateMemberProductAggregate WHERE Id IN :aggregateIds WITH USER_MODE';
        return new Map<Id, RebateMemberProductAggregate>((List<RebateMemberProductAggregate>) Database.query(soql));
    }

    private static String readRebateAggregateAttributes(RebateMemberProductAggregate aggregate) {
        if (aggregate == null || !isFieldAccessible(RebateMemberProductAggregate.SObjectType, RMPA_FIELD_REBATE_ATTRIBUTES)) {
            return null;
        }
        Object raw = aggregate.get(RMPA_FIELD_REBATE_ATTRIBUTES);
        if (raw == null) {
            return null;
        }
        return String.valueOf(raw);
    }

    private static List<RebateTraceTypes.TracePath> singleMemberOnlyPaths(
        RebateProgramMember member,
        TraceSchemaCache schema
    ) {
        RebateTraceTypes.TracePath path = new RebateTraceTypes.TracePath();
        path.pathIndex = 1;
        path.steps = new List<RebateTraceTypes.TraceStep>{
            step(1, schema.labelRebateProgramMember, 'RebateProgramMember', member.Id, member.Name, null)
        };
        return new List<RebateTraceTypes.TracePath>{ path };
    }

    private static List<RebateTraceTypes.TracePath> pathsThroughPayoutsOnly(
        RebateProgramMember member,
        List<RebateProgramMemberPayout> memberPayouts,
        TraceSchemaCache schema
    ) {
        List<RebateTraceTypes.TracePath> paths = new List<RebateTraceTypes.TracePath>();
        Integer i = 0;
        for (RebateProgramMemberPayout mp : memberPayouts) {
            i++;
            RebateTraceTypes.TracePath path = new RebateTraceTypes.TracePath();
            path.pathIndex = i;
            path.steps = new List<RebateTraceTypes.TraceStep>{
                step(1, schema.labelRebateProgramMember, 'RebateProgramMember', member.Id, member.Name, null),
                step(
                    2,
                    schema.labelRebateProgramMemberPayout,
                    'RebateProgramMemberPayout',
                    mp.Id,
                    mp.Name,
                    null
                )
            };
            paths.add(path);
        }
        return paths;
    }

    private static List<RebateTraceTypes.TracePath> pathsThroughTypePayouts(
        RebateProgramMember member,
        List<RebateProgramMemberPayout> memberPayouts,
        List<ProgramRebateTypePayout> typePayouts,
        TraceSchemaCache schema
    ) {
        Map<Id, RebateProgramMemberPayout> payoutById = new Map<Id, RebateProgramMemberPayout>(memberPayouts);
        List<RebateTraceTypes.TracePath> paths = new List<RebateTraceTypes.TracePath>();
        Integer i = 0;
        for (ProgramRebateTypePayout tp : typePayouts) {
            RebateProgramMemberPayout mp = payoutById.get(tp.RebateProgramMemberPayoutId);
            if (mp == null) {
                continue;
            }
            i++;
            RebateTraceTypes.TracePath path = new RebateTraceTypes.TracePath();
            path.pathIndex = i;
            path.steps = new List<RebateTraceTypes.TraceStep>{
                step(1, schema.labelRebateProgramMember, 'RebateProgramMember', member.Id, member.Name, null),
                step(
                    2,
                    schema.labelRebateProgramMemberPayout,
                    'RebateProgramMemberPayout',
                    mp.Id,
                    mp.Name,
                    null
                ),
                step(
                    3,
                    schema.labelProgramRebateTypePayout,
                    'ProgramRebateTypePayout',
                    tp.Id,
                    tp.Name,
                    null
                )
            };
            paths.add(path);
        }
        return paths;
    }

    private static TraceSchemaCache createTraceSchemaCache() {
        Schema.DescribeSObjectResult dRpm = RebateProgramMember.SObjectType.getDescribe();
        Schema.DescribeSObjectResult dRmpa = RebateMemberProductAggregate.SObjectType.getDescribe();
        return new TraceSchemaCache(
            dRpm.getKeyPrefix(),
            dRmpa.getKeyPrefix(),
            dRpm.getLabel(),
            RebateProgramMemberPayout.SObjectType.getDescribe().getLabel(),
            ProgramRebateTypePayout.SObjectType.getDescribe().getLabel(),
            ProgramRebateTypPayoutSrc.SObjectType.getDescribe().getLabel(),
            dRmpa.getLabel(),
            TransactionJournal.SObjectType.getDescribe().getLabel(),
            Label.RebateTrace_Step_OtherAggregate
        );
    }

    private class TraceSchemaCache {
        final String memberKeyPrefix;
        final String rmpaKeyPrefix;
        final String labelRebateProgramMember;
        final String labelRebateProgramMemberPayout;
        final String labelProgramRebateTypePayout;
        final String labelProgramRebateTypPayoutSrc;
        final String labelRebateMemberProductAggregate;
        final String labelTransactionJournal;
        final String labelOtherAggregate;

        TraceSchemaCache(
            String memberKeyPrefix,
            String rmpaKeyPrefix,
            String labelRebateProgramMember,
            String labelRebateProgramMemberPayout,
            String labelProgramRebateTypePayout,
            String labelProgramRebateTypPayoutSrc,
            String labelRebateMemberProductAggregate,
            String labelTransactionJournal,
            String labelOtherAggregate
        ) {
            this.memberKeyPrefix = memberKeyPrefix;
            this.rmpaKeyPrefix = rmpaKeyPrefix;
            this.labelRebateProgramMember = labelRebateProgramMember;
            this.labelRebateProgramMemberPayout = labelRebateProgramMemberPayout;
            this.labelProgramRebateTypePayout = labelProgramRebateTypePayout;
            this.labelProgramRebateTypPayoutSrc = labelProgramRebateTypPayoutSrc;
            this.labelRebateMemberProductAggregate = labelRebateMemberProductAggregate;
            this.labelTransactionJournal = labelTransactionJournal;
            this.labelOtherAggregate = labelOtherAggregate;
        }
    }

    private static RebateTraceTypes.TraceStep step(
        Integer order,
        String objectLabel,
        String objectApiName,
        Id recordId,
        String recordName,
        Decimal rebateAmount
    ) {
        RebateTraceTypes.TraceStep s = new RebateTraceTypes.TraceStep();
        s.stepOrder = order;
        s.objectLabel = objectLabel;
        s.objectApiName = objectApiName;
        s.recordId = recordId;
        s.recordName = recordName;
        s.rebateAmount = rebateAmount;
        return s;
    }

    private static Boolean isIdWithPrefix(Id value, String keyPrefix) {
        return value != null && !String.isBlank(keyPrefix) && String.valueOf(value).startsWith(keyPrefix);
    }
}
