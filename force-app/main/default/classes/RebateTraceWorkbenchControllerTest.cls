@IsTest
private class RebateTraceWorkbenchControllerTest {
    @IsTest
    static void workbench_activePrograms_includesActiveOnly() {
        Date startDate = Date.today();
        Date endDate = startDate.addMonths(1);

        RebateProgram draft = new RebateProgram(
            Name = 'WB Draft',
            Status = 'Draft',
            Frequency = 'Monthly',
            StartDate = startDate,
            EndDate = endDate.addMonths(6)
        );
        RebateProgram active = new RebateProgram(
            Name = 'WB Active',
            Status = 'Active',
            Frequency = 'Monthly',
            StartDate = startDate,
            EndDate = endDate.addMonths(6)
        );
        insert new List<RebateProgram>{ draft, active };

        Test.startTest();
        List<RebateTraceTypes.OptionRow> rows = RebateTraceWorkbenchController.getActiveRebatePrograms();
        Test.stopTest();

        Set<String> ids = new Set<String>();
        for (RebateTraceTypes.OptionRow r : rows) {
            ids.add(r.value);
        }
        System.assert(ids.contains(String.valueOf(active.Id)), 'Expected active program in list');
        System.assert(!ids.contains(String.valueOf(draft.Id)), 'Draft program should not appear');
    }

    @IsTest
    static void workbench_periodsForProgram_returnsRows() {
        Date startDate = Date.today();
        Date endDate = startDate.addMonths(1);

        RebateProgram program = new RebateProgram(
            Name = 'WB Period Program',
            Status = 'Active',
            Frequency = 'Monthly',
            StartDate = startDate,
            EndDate = endDate.addMonths(6)
        );
        insert program;

        RebateProgramPayoutPeriod period = new RebateProgramPayoutPeriod(
            Name = 'WB Period',
            RebateProgramId = program.Id,
            StartDate = startDate,
            EndDate = endDate,
            TransactionGracePeriodDate = endDate,
            PayoutCalculationDate = endDate,
            Status = 'Active'
        );
        insert period;

        Test.startTest();
        List<RebateTraceTypes.OptionRow> rows = RebateTraceWorkbenchController.getPayoutPeriodsForProgram(program.Id);
        Test.stopTest();

        System.assertEquals(1, rows.size());
        System.assertEquals(String.valueOf(period.Id), rows[0].value);
    }

    @IsTest
    static void workbench_getTraces_periodProgramMismatch_throws() {
        Date startDate = Date.today();
        Date endDate = startDate.addMonths(1);

        RebateProgram p1 = new RebateProgram(
            Name = 'WB P1',
            Status = 'Active',
            Frequency = 'Monthly',
            StartDate = startDate,
            EndDate = endDate.addMonths(6)
        );
        RebateProgram p2 = new RebateProgram(
            Name = 'WB P2',
            Status = 'Active',
            Frequency = 'Monthly',
            StartDate = startDate,
            EndDate = endDate.addMonths(6)
        );
        insert new List<RebateProgram>{ p1, p2 };

        RebateProgramPayoutPeriod periodOnP1 = new RebateProgramPayoutPeriod(
            Name = 'WB Period P1',
            RebateProgramId = p1.Id,
            StartDate = startDate,
            EndDate = endDate,
            TransactionGracePeriodDate = endDate,
            PayoutCalculationDate = endDate,
            Status = 'Active'
        );
        insert periodOnP1;

        Boolean threw = false;
        try {
            RebateTraceWorkbenchController.getTracesForProgramAndPeriod(p2.Id, periodOnP1.Id);
        } catch (AuraHandledException e) {
            threw = true;
        }
        System.assert(threw, 'Expected mismatch validation');
    }

    @IsTest
    static void workbench_createAdjustments_emptyInput_returnsEmpty() {
        Test.startTest();
        List<Id> created = RebateTraceWorkbenchController.createPayoutAdjustmentsForMemberPayouts(
            new List<Id>(),
            1,
            'c',
            'InReview'
        );
        Test.stopTest();
        System.assertEquals(0, created.size());
    }
}
