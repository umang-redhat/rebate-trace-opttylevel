@IsTest
private class RebateTraceControllerTest {
    @IsTest
    static void trace_nullMember_throws() {
        Boolean threw = false;
        try {
            RebateTraceController.traceFromRebateProgramMember(null);
        } catch (AuraHandledException e) {
            threw = true;
        }
        System.assert(threw, 'Expected validation for null member Id');
    }

    @IsTest
    static void trace_deletedMember_returnsEmpty() {
        RebateProgram program = new RebateProgram(
            Name = 'Deleted Member Program',
            Status = 'Draft',
            Frequency = 'Monthly',
            StartDate = Date.today(),
            EndDate = Date.today().addMonths(6)
        );
        insert program;

        RebateProgramMember member = new RebateProgramMember(
            Name = 'Deleted Member',
            RebateProgramId = program.Id
        );
        insert member;
        Id memberId = member.Id;
        delete member;

        List<RebateTraceTypes.TracePath> paths = RebateTraceController.traceFromRebateProgramMember(memberId);
        System.assertEquals(0, paths.size());
    }

    @IsTest
    static void trace_wrongObject_throws() {
        Account a = new Account(Name = 'Trace Test Account');
        insert a;

        Boolean threw = false;
        try {
            RebateTraceController.traceFromRebateProgramMember(a.Id);
        } catch (AuraHandledException e) {
            threw = true;
        }
        System.assert(threw, 'Expected validation for non-member Id');
    }

    @IsTest
    static void trace_forPeriod_nullPeriod_throws() {
        RebateProgram program = new RebateProgram(
            Name = 'Period Null Program',
            Status = 'Draft',
            Frequency = 'Monthly',
            StartDate = Date.today(),
            EndDate = Date.today().addMonths(6)
        );
        insert program;

        RebateProgramMember member = new RebateProgramMember(Name = 'Period Null Member', RebateProgramId = program.Id);
        insert member;

        Boolean threw = false;
        try {
            RebateTraceController.traceFromRebateProgramMemberForPeriod(member.Id, null);
        } catch (AuraHandledException e) {
            threw = true;
        }
        System.assert(threw, 'Expected validation when payout period is null');
    }

    @IsTest
    static void trace_forPeriod_otherPeriod_returnsEmpty() {
        Date startDate = Date.today();
        Date endDate = startDate.addMonths(1);

        RebateProgram program = new RebateProgram(
            Name = 'Period Scope Program',
            Status = 'Draft',
            Frequency = 'Monthly',
            StartDate = startDate,
            EndDate = endDate.addMonths(6)
        );
        insert program;

        RebateProgramPayoutPeriod periodA = new RebateProgramPayoutPeriod(
            Name = 'Period A',
            RebateProgramId = program.Id,
            StartDate = startDate,
            EndDate = endDate,
            TransactionGracePeriodDate = endDate,
            PayoutCalculationDate = endDate,
            Status = 'Active'
        );
        RebateProgramPayoutPeriod periodB = new RebateProgramPayoutPeriod(
            Name = 'Period B',
            RebateProgramId = program.Id,
            StartDate = endDate.addDays(1),
            EndDate = endDate.addMonths(1),
            TransactionGracePeriodDate = endDate.addMonths(1),
            PayoutCalculationDate = endDate.addMonths(1),
            Status = 'Active'
        );
        insert new List<RebateProgramPayoutPeriod>{ periodA, periodB };

        RebateProgramMember member = new RebateProgramMember(Name = 'Period Scope Member', RebateProgramId = program.Id);
        insert member;

        RebateProgramMemberPayout memberPayout = new RebateProgramMemberPayout(
            Name = 'Payout Period A',
            MemberId = member.Id,
            PeriodId = periodA.Id,
            Status = 'Interim'
        );
        insert memberPayout;

        Test.startTest();
        List<RebateTraceTypes.TracePath> paths = RebateTraceController.traceFromRebateProgramMemberForPeriod(member.Id, periodB.Id);
        Test.stopTest();

        System.assertEquals(0, paths.size(), 'No payouts in period B');
    }

    @IsTest
    static void trace_memberWithoutPayouts_returnsMemberStep() {
        RebateProgram program = new RebateProgram(
            Name = 'Trace Test Program',
            Status = 'Draft',
            Frequency = 'Monthly',
            StartDate = Date.today(),
            EndDate = Date.today().addMonths(6)
        );
        insert program;

        RebateProgramMember member = new RebateProgramMember(Name = 'Trace Member', RebateProgramId = program.Id);
        insert member;

        Test.startTest();
        List<RebateTraceTypes.TracePath> paths = RebateTraceController.traceFromRebateProgramMember(member.Id);
        Test.stopTest();

        System.assertEquals(1, paths.size(), 'One path with member only');
        System.assertEquals(1, paths[0].steps.size(), 'Single member step');
        System.assertEquals('RebateProgramMember', paths[0].steps[0].objectApiName);
    }

    @IsTest
    static void trace_memberWithPayout_noTypePayout_returnsTwoSteps() {
        Date startDate = Date.today();
        Date endDate = startDate.addMonths(1);

        RebateProgram program = new RebateProgram(
            Name = 'Trace Payout Only Program',
            Status = 'Draft',
            Frequency = 'Monthly',
            StartDate = startDate,
            EndDate = endDate.addMonths(6)
        );
        insert program;

        RebateProgramPayoutPeriod period = new RebateProgramPayoutPeriod(
            Name = 'Trace Payout Period',
            RebateProgramId = program.Id,
            StartDate = startDate,
            EndDate = endDate,
            TransactionGracePeriodDate = endDate,
            PayoutCalculationDate = endDate,
            Status = 'Active'
        );
        insert period;

        RebateProgramMember member = new RebateProgramMember(
            Name = 'Trace Payout Member',
            RebateProgramId = program.Id
        );
        insert member;

        RebateProgramMemberPayout memberPayout = new RebateProgramMemberPayout(
            Name = 'Trace Payout Row',
            MemberId = member.Id,
            PeriodId = period.Id,
            Status = 'Interim'
        );
        insert memberPayout;

        Test.startTest();
        List<RebateTraceTypes.TracePath> paths = RebateTraceController.traceFromRebateProgramMember(member.Id);
        Test.stopTest();

        System.assertEquals(1, paths.size());
        System.assertEquals(2, paths[0].steps.size());
        System.assertEquals('RebateProgramMemberPayout', paths[0].steps[1].objectApiName);
    }

    @IsTest
    static void trace_typePayoutWithoutSources_returnsThreeSteps_whenOrgHasOrphanTypePayout() {
        List<ProgramRebateTypePayout> orphans = [
            SELECT Id, RebateProgramMemberPayout.MemberId
            FROM ProgramRebateTypePayout
            WHERE Id NOT IN (SELECT ProgramRebateTypePayoutId FROM ProgramRebateTypPayoutSrc)
            LIMIT 1
        ];
        if (orphans.isEmpty()) {
            return;
        }

        Id memberId = orphans[0].RebateProgramMemberPayout.MemberId;
        Test.startTest();
        List<RebateTraceTypes.TracePath> paths = RebateTraceController.traceFromRebateProgramMember(memberId);
        Test.stopTest();

        Boolean foundThreeStepPath = false;
        for (RebateTraceTypes.TracePath p : paths) {
            if (p.steps != null && p.steps.size() == 3) {
                foundThreeStepPath = true;
                break;
            }
        }
        System.assert(foundThreeStepPath, 'Expected a member payout path ending at program rebate type payout');
    }

    @IsTest
    static void trace_fromSeedMember_executesFullQueryPath_whenSourcesExist() {
        List<ProgramRebateTypPayoutSrc> srcRows = [
            SELECT ProgramRebateTypePayout.RebateProgramMemberPayout.MemberId
            FROM ProgramRebateTypPayoutSrc
            LIMIT 1
        ];
        if (srcRows.isEmpty()) {
            return;
        }

        Id memberId = srcRows[0].ProgramRebateTypePayout.RebateProgramMemberPayout.MemberId;

        Test.startTest();
        List<RebateTraceTypes.TracePath> paths = RebateTraceController.traceFromRebateProgramMember(memberId);
        Test.stopTest();

        System.assert(!paths.isEmpty(), 'Expected trace rows when payout sources exist for the member');
    }

    @IsTest
    static void assemble_emptySources_returnsEmpty() {
        RebateProgram program = new RebateProgram(
            Name = 'Asm Empty Program',
            Status = 'Draft',
            Frequency = 'Monthly',
            StartDate = Date.today(),
            EndDate = Date.today().addMonths(6)
        );
        insert program;

        RebateProgramMember member = new RebateProgramMember(
            Name = 'Asm Empty Member',
            RebateProgramId = program.Id
        );
        insert member;

        List<RebateTraceTypes.TracePath> paths = RebateTraceController.assembleFromPayoutSources(
            member,
            new List<ProgramRebateTypPayoutSrc>(),
            new Map<Id, RebateProgramMemberPayout>(),
            new Map<Id, ProgramRebateTypePayout>(),
            new Map<Id, RebateMemberProductAggregate>(),
            new Map<Id, TransactionJournal>(),
            new Map<Id, Id>(),
            new Map<Id, String>()
        );

        System.assertEquals(0, paths.size());
    }

    @IsTest
    static void assemble_withInMemoryGraph_otherAggregateStep() {
        Account idTypePayout = new Account(Name = 'Key Type Payout');
        Account idMemberPayout = new Account(Name = 'Key Member Payout');
        Account idOtherAggregate = new Account(Name = 'Key Other Aggregate');
        Account idSource = new Account(Name = 'Key Source');
        insert new List<Account>{ idTypePayout, idMemberPayout, idOtherAggregate, idSource };

        RebateProgram program = new RebateProgram(
            Name = 'Asm Graph Program',
            Status = 'Draft',
            Frequency = 'Monthly',
            StartDate = Date.today(),
            EndDate = Date.today().addMonths(6)
        );
        insert program;

        RebateProgramMember member = new RebateProgramMember(
            Name = 'Asm Graph Member',
            RebateProgramId = program.Id
        );
        insert member;

        RebateProgramMemberPayout mp = (RebateProgramMemberPayout) JSON.deserialize(
            '{"attributes":{"type":"RebateProgramMemberPayout"},"Id":"' +
                idMemberPayout.Id +
                '","Name":"MP Row","MemberId":"' +
                member.Id +
                '"}',
            RebateProgramMemberPayout.class
        );

        ProgramRebateTypePayout tp = (ProgramRebateTypePayout) JSON.deserialize(
            '{"attributes":{"type":"ProgramRebateTypePayout"},"Id":"' +
                idTypePayout.Id +
                '","Name":"TP Row","RebateProgramMemberPayoutId":"' +
                idMemberPayout.Id +
                '"}',
            ProgramRebateTypePayout.class
        );

        ProgramRebateTypPayoutSrc src = (ProgramRebateTypPayoutSrc) JSON.deserialize(
            '{"attributes":{"type":"ProgramRebateTypPayoutSrc"},"Id":"' +
                idSource.Id +
                '","Name":"SRC Row","ProgramRebateTypePayoutId":"' +
                idTypePayout.Id +
                '","MemberId":"' +
                member.Id +
                '","RebateAmount":12.34,"AggregateIdentifierId":"' +
                idOtherAggregate.Id +
                '"}',
            ProgramRebateTypPayoutSrc.class
        );

        List<RebateTraceTypes.TracePath> paths = RebateTraceController.assembleFromPayoutSources(
            member,
            new List<ProgramRebateTypPayoutSrc>{ src },
            new Map<Id, RebateProgramMemberPayout>{ idMemberPayout.Id => mp },
            new Map<Id, ProgramRebateTypePayout>{ idTypePayout.Id => tp },
            new Map<Id, RebateMemberProductAggregate>(),
            new Map<Id, TransactionJournal>(),
            new Map<Id, Id>(),
            new Map<Id, String>()
        );

        System.assertEquals(1, paths.size());
        System.assertEquals(12.34, paths[0].calculatedRebateAmount);
        System.assertEquals(5, paths[0].steps.size());
        System.assertEquals('AggregateIdentifier', paths[0].steps[4].objectApiName);
    }

    @IsTest
    static void assemble_skipsWhenMemberPayoutMissing() {
        Account idTypePayout = new Account(Name = 'Missing MP TP');
        Account idMemberPayout = new Account(Name = 'Missing MP Key');
        Account idSource = new Account(Name = 'Missing MP SRC');
        insert new List<Account>{ idTypePayout, idMemberPayout, idSource };

        RebateProgram program = new RebateProgram(
            Name = 'Asm Missing MP Program',
            Status = 'Draft',
            Frequency = 'Monthly',
            StartDate = Date.today(),
            EndDate = Date.today().addMonths(6)
        );
        insert program;

        RebateProgramMember member = new RebateProgramMember(
            Name = 'Asm Missing MP Member',
            RebateProgramId = program.Id
        );
        insert member;

        ProgramRebateTypePayout tp = (ProgramRebateTypePayout) JSON.deserialize(
            '{"attributes":{"type":"ProgramRebateTypePayout"},"Id":"' +
                idTypePayout.Id +
                '","Name":"TP","RebateProgramMemberPayoutId":"' +
                idMemberPayout.Id +
                '"}',
            ProgramRebateTypePayout.class
        );

        ProgramRebateTypPayoutSrc src = (ProgramRebateTypPayoutSrc) JSON.deserialize(
            '{"attributes":{"type":"ProgramRebateTypPayoutSrc"},"Id":"' +
                idSource.Id +
                '","Name":"SRC","ProgramRebateTypePayoutId":"' +
                idTypePayout.Id +
                '","MemberId":"' +
                member.Id +
                '","RebateAmount":2,"AggregateIdentifierId":null}',
            ProgramRebateTypPayoutSrc.class
        );

        List<RebateTraceTypes.TracePath> paths = RebateTraceController.assembleFromPayoutSources(
            member,
            new List<ProgramRebateTypPayoutSrc>{ src },
            new Map<Id, RebateProgramMemberPayout>(),
            new Map<Id, ProgramRebateTypePayout>{ idTypePayout.Id => tp },
            new Map<Id, RebateMemberProductAggregate>(),
            new Map<Id, TransactionJournal>(),
            new Map<Id, Id>(),
            new Map<Id, String>()
        );

        System.assertEquals(0, paths.size());
    }

    @IsTest
    static void assemble_skipsWhenTypePayoutMissing() {
        RebateProgram program = new RebateProgram(
            Name = 'Asm Skip Program',
            Status = 'Draft',
            Frequency = 'Monthly',
            StartDate = Date.today(),
            EndDate = Date.today().addMonths(6)
        );
        insert program;

        RebateProgramMember member = new RebateProgramMember(
            Name = 'Asm Skip Member',
            RebateProgramId = program.Id
        );
        insert member;

        Account orphan = new Account(Name = 'Orphan Key');
        Account idSource = new Account(Name = 'Src Row');
        insert new List<Account>{ orphan, idSource };

        ProgramRebateTypPayoutSrc src = (ProgramRebateTypPayoutSrc) JSON.deserialize(
            '{"attributes":{"type":"ProgramRebateTypPayoutSrc"},"Id":"' +
                idSource.Id +
                '","Name":"SRC","ProgramRebateTypePayoutId":"' +
                orphan.Id +
                '","MemberId":"' +
                member.Id +
                '","RebateAmount":1,"AggregateIdentifierId":null}',
            ProgramRebateTypPayoutSrc.class
        );

        List<RebateTraceTypes.TracePath> paths = RebateTraceController.assembleFromPayoutSources(
            member,
            new List<ProgramRebateTypPayoutSrc>{ src },
            new Map<Id, RebateProgramMemberPayout>(),
            new Map<Id, ProgramRebateTypePayout>(),
            new Map<Id, RebateMemberProductAggregate>(),
            new Map<Id, TransactionJournal>(),
            new Map<Id, Id>(),
            new Map<Id, String>()
        );

        System.assertEquals(0, paths.size());
    }

    @IsTest
    static void assemble_productAggregate_missingJournalSkipsJournalStep() {
        List<RebateMemberProductAggregate> seeds = [SELECT Id, Name FROM RebateMemberProductAggregate LIMIT 1];
        if (seeds.isEmpty()) {
            return;
        }

        Account idTypePayout = new Account(Name = 'Miss TJ TP');
        Account idMemberPayout = new Account(Name = 'Miss TJ MP');
        Account idSource = new Account(Name = 'Miss TJ SRC');
        Account orphanJournalKey = new Account(Name = 'Orphan Journal Key');
        insert new List<Account>{ idTypePayout, idMemberPayout, idSource, orphanJournalKey };

        RebateProgram program = new RebateProgram(
            Name = 'Miss TJ Program',
            Status = 'Draft',
            Frequency = 'Monthly',
            StartDate = Date.today(),
            EndDate = Date.today().addMonths(6)
        );
        insert program;

        RebateProgramMember member = new RebateProgramMember(
            Name = 'Miss TJ Member',
            RebateProgramId = program.Id
        );
        insert member;

        RebateMemberProductAggregate seedAgg = seeds[0];
        RebateMemberProductAggregate agg = (RebateMemberProductAggregate) JSON.deserialize(
            '{"attributes":{"type":"RebateMemberProductAggregate"},"Id":"' +
                seedAgg.Id +
                '","Name":"' +
                String.escapeSingleQuotes(seedAgg.Name) +
                '","TransactionJournalId":"' +
                orphanJournalKey.Id +
                '"}',
            RebateMemberProductAggregate.class
        );

        RebateProgramMemberPayout mp = (RebateProgramMemberPayout) JSON.deserialize(
            '{"attributes":{"type":"RebateProgramMemberPayout"},"Id":"' +
                idMemberPayout.Id +
                '","Name":"MP","MemberId":"' +
                member.Id +
                '"}',
            RebateProgramMemberPayout.class
        );

        ProgramRebateTypePayout tp = (ProgramRebateTypePayout) JSON.deserialize(
            '{"attributes":{"type":"ProgramRebateTypePayout"},"Id":"' +
                idTypePayout.Id +
                '","Name":"TP","RebateProgramMemberPayoutId":"' +
                idMemberPayout.Id +
                '"}',
            ProgramRebateTypePayout.class
        );

        ProgramRebateTypPayoutSrc src = (ProgramRebateTypPayoutSrc) JSON.deserialize(
            '{"attributes":{"type":"ProgramRebateTypPayoutSrc"},"Id":"' +
                idSource.Id +
                '","Name":"SRC","ProgramRebateTypePayoutId":"' +
                idTypePayout.Id +
                '","MemberId":"' +
                member.Id +
                '","RebateAmount":3,"AggregateIdentifierId":"' +
                seedAgg.Id +
                '"}',
            ProgramRebateTypPayoutSrc.class
        );

        List<RebateTraceTypes.TracePath> paths = RebateTraceController.assembleFromPayoutSources(
            member,
            new List<ProgramRebateTypPayoutSrc>{ src },
            new Map<Id, RebateProgramMemberPayout>{ idMemberPayout.Id => mp },
            new Map<Id, ProgramRebateTypePayout>{ idTypePayout.Id => tp },
            new Map<Id, RebateMemberProductAggregate>{ seedAgg.Id => agg },
            new Map<Id, TransactionJournal>(),
            new Map<Id, Id>(),
            new Map<Id, String>()
        );

        System.assertEquals(1, paths.size());
        System.assertEquals(5, paths[0].steps.size());
    }

    @IsTest
    static void assemble_productAggregate_nullHeaderJournalUsesFallback() {
        List<RebateMemberProductAggregate> seeds = [SELECT Id, Name FROM RebateMemberProductAggregate LIMIT 1];
        if (seeds.isEmpty()) {
            return;
        }

        Account idTypePayout = new Account(Name = 'Fallback TP');
        Account idMemberPayout = new Account(Name = 'Fallback MP');
        Account idSource = new Account(Name = 'Fallback SRC');
        insert new List<Account>{ idTypePayout, idMemberPayout, idSource };

        RebateProgram program = new RebateProgram(
            Name = 'Fallback TJ Program',
            Status = 'Draft',
            Frequency = 'Monthly',
            StartDate = Date.today(),
            EndDate = Date.today().addMonths(6)
        );
        insert program;

        RebateProgramMember member = new RebateProgramMember(
            Name = 'Fallback TJ Member',
            RebateProgramId = program.Id
        );
        insert member;

        TransactionJournal journal = new TransactionJournal(ActivityDate = System.now());
        insert journal;

        RebateMemberProductAggregate seedAgg = seeds[0];
        RebateMemberProductAggregate agg = (RebateMemberProductAggregate) JSON.deserialize(
            '{"attributes":{"type":"RebateMemberProductAggregate"},"Id":"' +
                seedAgg.Id +
                '","Name":"' +
                String.escapeSingleQuotes(seedAgg.Name) +
                '"}',
            RebateMemberProductAggregate.class
        );

        RebateProgramMemberPayout mp = (RebateProgramMemberPayout) JSON.deserialize(
            '{"attributes":{"type":"RebateProgramMemberPayout"},"Id":"' +
                idMemberPayout.Id +
                '","Name":"MP","MemberId":"' +
                member.Id +
                '"}',
            RebateProgramMemberPayout.class
        );

        ProgramRebateTypePayout tp = (ProgramRebateTypePayout) JSON.deserialize(
            '{"attributes":{"type":"ProgramRebateTypePayout"},"Id":"' +
                idTypePayout.Id +
                '","Name":"TP","RebateProgramMemberPayoutId":"' +
                idMemberPayout.Id +
                '"}',
            ProgramRebateTypePayout.class
        );

        ProgramRebateTypPayoutSrc src = (ProgramRebateTypPayoutSrc) JSON.deserialize(
            '{"attributes":{"type":"ProgramRebateTypPayoutSrc"},"Id":"' +
                idSource.Id +
                '","Name":"SRC","ProgramRebateTypePayoutId":"' +
                idTypePayout.Id +
                '","MemberId":"' +
                member.Id +
                '","RebateAmount":4,"AggregateIdentifierId":"' +
                seedAgg.Id +
                '"}',
            ProgramRebateTypPayoutSrc.class
        );

        Map<Id, Id> fallbackJournalByAggregate = new Map<Id, Id>{ seedAgg.Id => journal.Id };

        List<RebateTraceTypes.TracePath> paths = RebateTraceController.assembleFromPayoutSourcesWithJournalFallback(
            member,
            new List<ProgramRebateTypPayoutSrc>{ src },
            new Map<Id, RebateProgramMemberPayout>{ idMemberPayout.Id => mp },
            new Map<Id, ProgramRebateTypePayout>{ idTypePayout.Id => tp },
            new Map<Id, RebateMemberProductAggregate>{ seedAgg.Id => agg },
            new Map<Id, TransactionJournal>{ journal.Id => journal },
            new Map<Id, Id>(),
            new Map<Id, String>(),
            fallbackJournalByAggregate
        );

        System.assertEquals(1, paths.size());
        System.assertEquals(6, paths[0].steps.size());
        System.assertEquals('TransactionJournal', paths[0].steps[5].objectApiName);
        System.assertEquals(journal.Id, paths[0].steps[5].recordId);
    }

    @IsTest
    static void assemble_productAggregate_journalWithoutOpportunity() {
        List<RebateMemberProductAggregate> seeds = [SELECT Id, Name FROM RebateMemberProductAggregate LIMIT 1];
        if (seeds.isEmpty()) {
            return;
        }

        Account idTypePayout = new Account(Name = 'RMPA TP');
        Account idMemberPayout = new Account(Name = 'RMPA MP');
        Account idSource = new Account(Name = 'RMPA SRC');
        insert new List<Account>{ idTypePayout, idMemberPayout, idSource };

        RebateProgram program = new RebateProgram(
            Name = 'RMPA Asm Program',
            Status = 'Draft',
            Frequency = 'Monthly',
            StartDate = Date.today(),
            EndDate = Date.today().addMonths(6)
        );
        insert program;

        RebateProgramMember member = new RebateProgramMember(
            Name = 'RMPA Asm Member',
            RebateProgramId = program.Id
        );
        insert member;

        TransactionJournal journal = new TransactionJournal(ActivityDate = System.now());
        insert journal;

        RebateMemberProductAggregate seedAgg = seeds[0];
        RebateMemberProductAggregate agg = (RebateMemberProductAggregate) JSON.deserialize(
            '{"attributes":{"type":"RebateMemberProductAggregate"},"Id":"' +
                seedAgg.Id +
                '","Name":"' +
                String.escapeSingleQuotes(seedAgg.Name) +
                '","TransactionJournalId":"' +
                journal.Id +
                '"}',
            RebateMemberProductAggregate.class
        );

        RebateProgramMemberPayout mp = (RebateProgramMemberPayout) JSON.deserialize(
            '{"attributes":{"type":"RebateProgramMemberPayout"},"Id":"' +
                idMemberPayout.Id +
                '","Name":"MP","MemberId":"' +
                member.Id +
                '"}',
            RebateProgramMemberPayout.class
        );

        ProgramRebateTypePayout tp = (ProgramRebateTypePayout) JSON.deserialize(
            '{"attributes":{"type":"ProgramRebateTypePayout"},"Id":"' +
                idTypePayout.Id +
                '","Name":"TP","RebateProgramMemberPayoutId":"' +
                idMemberPayout.Id +
                '"}',
            ProgramRebateTypePayout.class
        );

        ProgramRebateTypPayoutSrc src = (ProgramRebateTypPayoutSrc) JSON.deserialize(
            '{"attributes":{"type":"ProgramRebateTypPayoutSrc"},"Id":"' +
                idSource.Id +
                '","Name":"SRC","ProgramRebateTypePayoutId":"' +
                idTypePayout.Id +
                '","MemberId":"' +
                member.Id +
                '","RebateAmount":7,"AggregateIdentifierId":"' +
                seedAgg.Id +
                '"}',
            ProgramRebateTypPayoutSrc.class
        );

        List<RebateTraceTypes.TracePath> paths = RebateTraceController.assembleFromPayoutSources(
            member,
            new List<ProgramRebateTypPayoutSrc>{ src },
            new Map<Id, RebateProgramMemberPayout>{ idMemberPayout.Id => mp },
            new Map<Id, ProgramRebateTypePayout>{ idTypePayout.Id => tp },
            new Map<Id, RebateMemberProductAggregate>{ seedAgg.Id => agg },
            new Map<Id, TransactionJournal>{ journal.Id => journal },
            new Map<Id, Id>(),
            new Map<Id, String>()
        );

        System.assertEquals(1, paths.size());
        System.assertEquals(7, paths[0].calculatedRebateAmount);
        System.assertEquals(6, paths[0].steps.size());
        System.assertEquals(null, paths[0].opportunityId);
    }

    @IsTest
    static void assemble_withProductAggregateAndJournal() {
        List<RebateMemberProductAggregate> seeds = [
            SELECT Id, Name, TransactionJournalId
            FROM RebateMemberProductAggregate
            WHERE TransactionJournalId != NULL
            LIMIT 1
        ];
        if (seeds.isEmpty()) {
            return;
        }

        RebateMemberProductAggregate seedAgg = seeds[0];
        TransactionJournal tj = [
            SELECT Id, Name
            FROM TransactionJournal
            WHERE Id = :seedAgg.TransactionJournalId
            LIMIT 1
        ][0];

        List<ProgramRebateTypPayoutSrc> srcRows = [
            SELECT Id, Name, ProgramRebateTypePayoutId, RebateAmount, AggregateIdentifierId
            FROM ProgramRebateTypPayoutSrc
            WHERE AggregateIdentifierId = :seedAgg.Id
            LIMIT 1
        ];
        if (srcRows.isEmpty()) {
            return;
        }

        ProgramRebateTypPayoutSrc src = srcRows[0];
        ProgramRebateTypePayout tp = [
            SELECT Id, Name, RebateProgramMemberPayoutId
            FROM ProgramRebateTypePayout
            WHERE Id = :src.ProgramRebateTypePayoutId
            LIMIT 1
        ][0];
        RebateProgramMemberPayout mp = [
            SELECT Id, Name, MemberId
            FROM RebateProgramMemberPayout
            WHERE Id = :tp.RebateProgramMemberPayoutId
            LIMIT 1
        ][0];
        RebateProgramMember member = [
            SELECT Id, Name
            FROM RebateProgramMember
            WHERE Id = :mp.MemberId
            LIMIT 1
        ][0];

        Map<Id, Id> oppByJournal = new Map<Id, Id>();
        Map<Id, String> oppNameById = new Map<Id, String>();
        Schema.SObjectField assocFld = TransactionJournal.SObjectType.getDescribe().fields.getMap()
            .get('associated_opportunities__c');
        Schema.SObjectField numFld = Opportunity.SObjectType.getDescribe().fields.getMap().get('opportunity_number__c');
        if (
            assocFld != null &&
            numFld != null &&
            assocFld.getDescribe().isAccessible() &&
            numFld.getDescribe().isAccessible()
        ) {
            List<SObject> tjRows = Database.queryWithBinds(
                'SELECT Id, Associated_Opportunities__c FROM TransactionJournal WHERE Id = :jid',
                new Map<String, Object>{ 'jid' => tj.Id },
                AccessLevel.USER_MODE
            );
            if (!tjRows.isEmpty()) {
                String rawAssoc = (String) tjRows[0].get('Associated_Opportunities__c');
                String onum;
                if (String.isNotBlank(rawAssoc)) {
                    onum = null;
                    for (String part : rawAssoc.trim().split(',')) {
                        String t = part.trim();
                        if (!String.isBlank(t)) {
                            onum = t;
                            break;
                        }
                    }
                }
                if (String.isNotBlank(onum)) {
                    List<SObject> opps = Database.queryWithBinds(
                        'SELECT Id, Name FROM Opportunity WHERE Opportunity_Number__c = :onum LIMIT 1',
                        new Map<String, Object>{ 'onum' => onum },
                        AccessLevel.USER_MODE
                    );
                    if (!opps.isEmpty()) {
                        Id oid = (Id) opps[0].get('Id');
                        oppByJournal.put(tj.Id, oid);
                        oppNameById.put(oid, (String) opps[0].get('Name'));
                    }
                }
            }
        }

        List<RebateTraceTypes.TracePath> paths = RebateTraceController.assembleFromPayoutSources(
            member,
            new List<ProgramRebateTypPayoutSrc>{ src },
            new Map<Id, RebateProgramMemberPayout>{ mp.Id => mp },
            new Map<Id, ProgramRebateTypePayout>{ tp.Id => tp },
            new Map<Id, RebateMemberProductAggregate>{ seedAgg.Id => seedAgg },
            new Map<Id, TransactionJournal>{ tj.Id => tj },
            oppByJournal,
            oppNameById
        );

        System.assertEquals(1, paths.size());
        System.assertEquals(6, paths[0].steps.size());
    }

    @IsTest
    static void firstCommaSeparatedToken_usesFirstNonBlankSegment() {
        System.assertEquals(null, RebateTraceController.firstCommaSeparatedToken(null));
        System.assertEquals(null, RebateTraceController.firstCommaSeparatedToken(''));
        System.assertEquals(null, RebateTraceController.firstCommaSeparatedToken(' , , '));
        System.assertEquals('OPP-1', RebateTraceController.firstCommaSeparatedToken('OPP-1,OPP-2'));
        System.assertEquals('OPP-2', RebateTraceController.firstCommaSeparatedToken(' , OPP-2,OPP-3'));
        System.assertEquals('ONLY', RebateTraceController.firstCommaSeparatedToken('ONLY'));
    }
}
